package owntracks

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"strings"
)

var (
	// ErrEmptyBody is returned when a request body contains only whitespace.
	ErrEmptyBody = errors.New("empty body")
	// ErrTooLarge is returned when the body exceeds the configured byte limit.
	ErrTooLarge = errors.New("body too large")
)

// Payload contains the OwnTracks fields the bridge needs for routing,
// forwarding, and POI creation.
//
// Coordinate fields are pointers so the handler can distinguish zero-valued
// coordinates from fields that were absent in the request.
type Payload struct {
	Type      string   `json:"_type"`
	Lat       *float64 `json:"lat"`
	Lon       *float64 `json:"lon"`
	TST       *int64   `json:"tst"`
	TID       string   `json:"tid"`
	Acc       *float64 `json:"acc"`
	POI       string   `json:"poi"`
	InRegions []string `json:"inregions"`
	InRIDs    []string `json:"inrids"`
}

// Parse reads and validates one OwnTracks JSON payload.
//
// It returns both the parsed subset and the original bytes. The original bytes
// are important: for _type "location", Dawarich should receive the phone's
// payload as unchanged as possible.
func Parse(r io.Reader, maxBytes int64) (Payload, []byte, error) {
	limited := httpMaxBytesReader{r: r, n: maxBytes + 1}
	raw, err := io.ReadAll(&limited)
	if err != nil {
		return Payload{}, nil, err
	}
	if int64(len(raw)) > maxBytes {
		return Payload{}, nil, ErrTooLarge
	}
	if len(bytes.TrimSpace(raw)) == 0 {
		return Payload{}, nil, ErrEmptyBody
	}

	var payload Payload
	dec := json.NewDecoder(bytes.NewReader(raw))
	if err := dec.Decode(&payload); err != nil {
		return Payload{}, nil, err
	}
	if dec.Decode(&struct{}{}) != io.EOF {
		return Payload{}, nil, errors.New("multiple JSON values")
	}
	payload.POI = strings.TrimSpace(payload.POI)
	return payload, raw, nil
}

type httpMaxBytesReader struct {
	r io.Reader
	n int64
}

func (r *httpMaxBytesReader) Read(p []byte) (int, error) {
	if r.n <= 0 {
		return 0, io.EOF
	}
	if int64(len(p)) > r.n {
		p = p[:r.n]
	}
	n, err := r.r.Read(p)
	r.n -= int64(n)
	return n, err
}

// IsLocation reports whether the payload is an OwnTracks location point.
func IsLocation(p Payload) bool {
	return p.Type == "location"
}
