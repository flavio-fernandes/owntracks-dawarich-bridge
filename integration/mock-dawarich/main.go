package main

import (
	"encoding/json"
	"log"
	"net/http"
	"os"
	"sync"
)

type server struct {
	apiKey string
	mu     sync.Mutex
	places []place
	points int
	nextID int
}

type place struct {
	ID          int      `json:"id"`
	Name        string   `json:"name"`
	Latitude    float64  `json:"latitude"`
	Longitude   float64  `json:"longitude"`
	Source      string   `json:"source"`
	Note        string   `json:"note"`
	Icon        string   `json:"icon,omitempty"`
	Color       string   `json:"color,omitempty"`
	VisitsCount int      `json:"visits_count"`
	CreatedAt   string   `json:"created_at,omitempty"`
	Tags        []string `json:"tags,omitempty"`
}

type createPlaceRequest struct {
	Place place `json:"place"`
}

func main() {
	apiKey := os.Getenv("MOCK_DAWARICH_API_KEY")
	if apiKey == "" {
		apiKey = "replace-me"
	}
	s := &server{apiKey: apiKey, nextID: 1}

	mux := http.NewServeMux()
	mux.HandleFunc("/api/v1/owntracks/points", s.pointsHandler)
	mux.HandleFunc("/api/v1/places", s.placesHandler)
	mux.HandleFunc("/debug/state", s.stateHandler)
	log.Fatal(http.ListenAndServe(":8080", mux))
}

func (s *server) checkKey(w http.ResponseWriter, r *http.Request) bool {
	if r.URL.Query().Get("api_key") != s.apiKey {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "bad api key"})
		return false
	}
	return true
}

func (s *server) pointsHandler(w http.ResponseWriter, r *http.Request) {
	if !s.checkKey(w, r) {
		return
	}
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "method not allowed"})
		return
	}
	var payload map[string]any
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 65536)).Decode(&payload); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "bad json"})
		return
	}
	s.mu.Lock()
	s.points++
	points := s.points
	s.mu.Unlock()
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "points": points})
}

func (s *server) placesHandler(w http.ResponseWriter, r *http.Request) {
	if !s.checkKey(w, r) {
		return
	}
	switch r.Method {
	case http.MethodGet:
		s.mu.Lock()
		places := append([]place(nil), s.places...)
		s.mu.Unlock()
		writeJSON(w, http.StatusOK, places)
	case http.MethodPost:
		var req createPlaceRequest
		if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 65536)).Decode(&req); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "bad json"})
			return
		}
		s.mu.Lock()
		req.Place.ID = s.nextID
		s.nextID++
		s.places = append(s.places, req.Place)
		s.mu.Unlock()
		writeJSON(w, http.StatusCreated, req.Place)
	default:
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "method not allowed"})
	}
}

func (s *server) stateHandler(w http.ResponseWriter, r *http.Request) {
	s.mu.Lock()
	defer s.mu.Unlock()
	writeJSON(w, http.StatusOK, map[string]any{
		"points": s.points,
		"places": s.places,
	})
}

func writeJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(value)
}
