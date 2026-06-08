package bridge

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strings"

	"github.com/flavio-fernandes/owntracks-dawarich-bridge/internal/dawarich"
	"github.com/flavio-fernandes/owntracks-dawarich-bridge/internal/geo"
	"github.com/flavio-fernandes/owntracks-dawarich-bridge/internal/owntracks"
)

// Dawarich is the Dawarich behavior the HTTP handler depends on.
//
// The interface keeps handler tests fast and precise while the production
// implementation lives in internal/dawarich.
type Dawarich interface {
	PostPoint(context.Context, []byte) error
	Places(context.Context) ([]dawarich.Place, error)
	CreatePlace(context.Context, dawarich.CreatePlace) error
}

// Handler owns the HTTP routes and bridge workflow.
type Handler struct {
	cfg      Config
	dawarich Dawarich
	log      *slog.Logger
}

// response is the sanitized response envelope returned by the ingest endpoint.
// It deliberately excludes raw payloads, auth details, API keys, and exact
// coordinates.
type response struct {
	OK           bool   `json:"ok"`
	Error        string `json:"error,omitempty"`
	Forwarded    bool   `json:"forwarded"`
	Ignored      bool   `json:"ignored,omitempty"`
	PlaceCreated bool   `json:"place_created"`
	Duplicate    bool   `json:"duplicate"`
	PlaceSkipped bool   `json:"place_skipped,omitempty"`
}

// NewHandler creates an HTTP bridge handler.
func NewHandler(cfg Config, daw Dawarich, log *slog.Logger) *Handler {
	if log == nil {
		log = slog.Default()
	}
	return &Handler{cfg: cfg, dawarich: daw, log: log}
}

// Routes returns the HTTP route set exposed by the bridge.
func (h *Handler) Routes() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/healthz", h.health)
	mux.HandleFunc(h.cfg.OwnTracksPath, h.owntracks)
	return mux
}

func (h *Handler) health(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeJSON(w, http.StatusMethodNotAllowed, response{OK: false, Error: "method_not_allowed"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (h *Handler) owntracks(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, response{OK: false, Error: "method_not_allowed"})
		return
	}
	if !authorized(r, h.cfg) {
		w.Header().Set("WWW-Authenticate", `Basic realm="owntracks-dawarich-bridge"`)
		writeJSON(w, http.StatusUnauthorized, response{OK: false, Error: "unauthorized"})
		return
	}

	payload, raw, err := owntracks.Parse(r.Body, h.cfg.MaxBodyBytes)
	if err != nil {
		switch {
		case errors.Is(err, owntracks.ErrTooLarge):
			writeJSON(w, http.StatusRequestEntityTooLarge, response{OK: false, Error: "body_too_large"})
		case errors.Is(err, owntracks.ErrEmptyBody):
			writeJSON(w, http.StatusBadRequest, response{OK: false, Error: "empty_body"})
		default:
			writeJSON(w, http.StatusBadRequest, response{OK: false, Error: "invalid_json"})
		}
		return
	}

	if !owntracks.IsLocation(payload) {
		// OwnTracks sends non-location events too. Accepting and ignoring them
		// keeps client behavior boring while avoiding accidental Dawarich writes.
		writeJSON(w, http.StatusOK, response{OK: true, Ignored: true})
		return
	}

	// Forward the original JSON bytes to preserve unknown OwnTracks fields.
	if err := h.dawarich.PostPoint(r.Context(), raw); err != nil {
		h.log.Warn("failed to forward point", "error", err)
		writeJSON(w, http.StatusBadGateway, response{OK: false, Error: "dawarich_points_error"})
		return
	}

	resp := response{OK: true, Forwarded: true}
	if payload.POI == "" {
		writeJSON(w, http.StatusOK, resp)
		return
	}
	if payload.Lat == nil || payload.Lon == nil {
		// Dawarich can still receive the original point payload, but Place
		// creation needs coordinates for dedupe and create requests.
		resp.PlaceSkipped = true
		writeJSON(w, http.StatusOK, resp)
		return
	}

	duplicate, err := h.duplicatePlace(r.Context(), payload.POI, *payload.Lat, *payload.Lon)
	if err != nil {
		h.log.Warn("failed to list places", "error", err)
		writeJSON(w, http.StatusBadGateway, response{OK: false, Error: "dawarich_places_error", Forwarded: true})
		return
	}
	if duplicate {
		resp.Duplicate = true
		writeJSON(w, http.StatusOK, resp)
		return
	}

	err = h.dawarich.CreatePlace(r.Context(), dawarich.CreatePlace{
		Name:      payload.POI,
		Latitude:  *payload.Lat,
		Longitude: *payload.Lon,
		Source:    "manual",
		Note:      placeNote(payload),
	})
	if err != nil {
		h.log.Warn("failed to create place", "error", err)
		writeJSON(w, http.StatusBadGateway, response{OK: false, Error: "dawarich_place_create_error", Forwarded: true})
		return
	}
	resp.PlaceCreated = true
	writeJSON(w, http.StatusOK, resp)
}

// duplicatePlace checks for an existing place with the same normalized name
// within the configured radius.
func (h *Handler) duplicatePlace(ctx context.Context, name string, lat, lon float64) (bool, error) {
	places, err := h.dawarich.Places(ctx)
	if err != nil {
		return false, err
	}
	want := normalizePlaceName(name)
	for _, place := range places {
		if normalizePlaceName(place.Name) != want {
			continue
		}
		if geo.HaversineMeters(lat, lon, place.Latitude, place.Longitude) <= h.cfg.DedupeRadius {
			return true, nil
		}
	}
	return false, nil
}

// normalizePlaceName applies the v1 dedupe normalization: trim whitespace,
// collapse internal whitespace, and case-fold.
func normalizePlaceName(name string) string {
	return strings.ToLower(strings.Join(strings.Fields(strings.TrimSpace(name)), " "))
}

// placeNote records small OwnTracks metadata for operator context without
// storing the raw request body in Dawarich Places.
func placeNote(p owntracks.Payload) string {
	parts := []string{"Created from OwnTracks POI"}
	if p.TST != nil {
		parts = append(parts, fmt.Sprintf("owntracks_tst=%d", *p.TST))
	}
	if strings.TrimSpace(p.TID) != "" {
		parts = append(parts, "tid="+strings.TrimSpace(p.TID))
	}
	return strings.Join(parts, "; ")
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}
