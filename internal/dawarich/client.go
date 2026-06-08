package dawarich

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
)

// Client talks to Dawarich over HTTP.
//
// It owns the Dawarich base URL, API key, and outbound HTTP client. The API key
// is appended only to Dawarich requests and should never be logged by callers.
type Client struct {
	baseURL string
	apiKey  string
	http    *http.Client
}

// Place is the subset of Dawarich Place fields needed for POI dedupe.
//
// Dawarich may return additional fields; encoding/json ignores them.
type Place struct {
	ID        any     `json:"id"`
	Name      string  `json:"name"`
	Latitude  float64 `json:"latitude"`
	Longitude float64 `json:"longitude"`
	Source    string  `json:"source"`
	Note      string  `json:"note"`
}

// CreatePlaceRequest is the request envelope expected by Dawarich.
type CreatePlaceRequest struct {
	Place CreatePlace `json:"place"`
}

// CreatePlace is the payload used to create a Dawarich Place.
type CreatePlace struct {
	Name      string  `json:"name"`
	Latitude  float64 `json:"latitude"`
	Longitude float64 `json:"longitude"`
	Source    string  `json:"source"`
	Note      string  `json:"note"`
}

// New creates a Dawarich API client.
//
// baseURL should be the Dawarich origin without a trailing API path. apiKey is
// kept private inside the client and is only placed on outbound Dawarich
// requests.
func New(baseURL, apiKey string, httpClient *http.Client) (*Client, error) {
	baseURL = strings.TrimRight(strings.TrimSpace(baseURL), "/")
	if baseURL == "" {
		return nil, errors.New("DAWARICH_URL is required")
	}
	if strings.TrimSpace(apiKey) == "" {
		return nil, errors.New("DAWARICH_API_KEY is required")
	}
	if _, err := url.ParseRequestURI(baseURL); err != nil {
		return nil, fmt.Errorf("invalid DAWARICH_URL: %w", err)
	}
	if httpClient == nil {
		httpClient = http.DefaultClient
	}
	return &Client{baseURL: baseURL, apiKey: apiKey, http: httpClient}, nil
}

// PostPoint forwards an OwnTracks location payload to Dawarich.
//
// The raw payload is supplied by the bridge so unknown OwnTracks fields survive
// forwarding.
func (c *Client) PostPoint(ctx context.Context, raw []byte) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, c.endpoint("/api/v1/owntracks/points"), bytes.NewReader(raw))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := c.http.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode > 299 {
		return statusError("dawarich points", resp)
	}
	return nil
}

// Places returns Dawarich Places using a defensive response parser because
// observed Dawarich versions may return either a plain array or a wrapped list.
func (c *Client) Places(ctx context.Context) ([]Place, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, c.endpoint("/api/v1/places"), nil)
	if err != nil {
		return nil, err
	}
	resp, err := c.http.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode > 299 {
		return nil, statusError("dawarich places", resp)
	}
	var body json.RawMessage
	if err := json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(&body); err != nil {
		return nil, err
	}
	return parsePlaces(body)
}

// CreatePlace creates a Dawarich Place.
func (c *Client) CreatePlace(ctx context.Context, place CreatePlace) error {
	payload, err := json.Marshal(CreatePlaceRequest{Place: place})
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, c.endpoint("/api/v1/places"), bytes.NewReader(payload))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := c.http.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode > 299 {
		return statusError("dawarich place create", resp)
	}
	return nil
}

func (c *Client) endpoint(path string) string {
	u, _ := url.Parse(c.baseURL + path)
	q := u.Query()
	q.Set("api_key", c.apiKey)
	u.RawQuery = q.Encode()
	return u.String()
}

func statusError(where string, resp *http.Response) error {
	return fmt.Errorf("%s returned HTTP %d", where, resp.StatusCode)
}

// parsePlaces tolerates the response shapes observed during design: a direct
// array, or an object wrapping the array under common pagination keys.
func parsePlaces(raw json.RawMessage) ([]Place, error) {
	var direct []Place
	if err := json.Unmarshal(raw, &direct); err == nil {
		return direct, nil
	}

	var wrapped map[string]json.RawMessage
	if err := json.Unmarshal(raw, &wrapped); err != nil {
		return nil, err
	}
	for _, key := range []string{"places", "data", "results"} {
		if value, ok := wrapped[key]; ok {
			var places []Place
			if err := json.Unmarshal(value, &places); err == nil {
				return places, nil
			}
		}
	}
	return nil, errors.New("unsupported places response shape")
}
