package bridge

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/flavio-fernandes/owntracks-dawarich-bridge/internal/dawarich"
)

type fakeDawarich struct {
	points    int
	places    []dawarich.Place
	created   []dawarich.CreatePlace
	pointsErr error
	placesErr error
	createErr error
}

func (f *fakeDawarich) PostPoint(context.Context, []byte) error {
	f.points++
	return f.pointsErr
}

func (f *fakeDawarich) Places(context.Context) ([]dawarich.Place, error) {
	return f.places, f.placesErr
}

func (f *fakeDawarich) CreatePlace(_ context.Context, p dawarich.CreatePlace) error {
	f.created = append(f.created, p)
	return f.createErr
}

func testConfig() Config {
	return Config{
		OwnTracksPath:     "/owntracks",
		DawarichURL:       "http://example.test",
		DawarichAPIKey:    "key",
		BridgeToken:       "secret",
		BasicAuthUsername: "owntracks",
		DedupeRadius:      150,
		MaxBodyBytes:      65536,
	}
}

func doReq(h http.Handler, method, path, body, auth string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(method, path, strings.NewReader(body))
	if auth != "" {
		req.Header.Set("Authorization", auth)
	}
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	return rr
}

func location(poi string) string {
	return `{"_type":"location","lat":42.000001,"lon":-71.000001,"tst":1710000000,"tid":"ff","poi":` + strconvQuote(poi) + `}`
}

func strconvQuote(s string) string {
	b, _ := json.Marshal(s)
	return string(b)
}

func TestHealth(t *testing.T) {
	h := NewHandler(testConfig(), &fakeDawarich{}, nil).Routes()
	rr := doReq(h, http.MethodGet, "/healthz", "", "")
	if rr.Code != http.StatusOK {
		t.Fatalf("status = %d", rr.Code)
	}
}

func TestAuth(t *testing.T) {
	cfg := testConfig()
	h := NewHandler(cfg, &fakeDawarich{}, nil).Routes()
	for _, tc := range []struct {
		name string
		auth string
		code int
	}{
		{"missing", "", http.StatusUnauthorized},
		{"bad bearer", "Bearer nope", http.StatusUnauthorized},
		{"good bearer", "Bearer secret", http.StatusOK},
	} {
		rr := doReq(h, http.MethodPost, "/owntracks", `{"_type":"transition"}`, tc.auth)
		if rr.Code != tc.code {
			t.Fatalf("%s status = %d, want %d", tc.name, rr.Code, tc.code)
		}
	}
}

func TestBasicAuthRequiresUsernameAndPassword(t *testing.T) {
	h := NewHandler(testConfig(), &fakeDawarich{}, nil).Routes()
	req := httptest.NewRequest(http.MethodPost, "/owntracks", strings.NewReader(`{"_type":"transition"}`))
	req.SetBasicAuth("wrong", "secret")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusUnauthorized {
		t.Fatalf("wrong username status = %d", rr.Code)
	}

	req = httptest.NewRequest(http.MethodPost, "/owntracks", strings.NewReader(`{"_type":"transition"}`))
	req.SetBasicAuth("owntracks", "secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("good basic status = %d", rr.Code)
	}
}

func TestQueryTokenOnlyWhenAllowed(t *testing.T) {
	cfg := testConfig()
	h := NewHandler(cfg, &fakeDawarich{}, nil).Routes()
	rr := doReq(h, http.MethodPost, "/owntracks?token=secret", `{"_type":"transition"}`, "")
	if rr.Code != http.StatusUnauthorized {
		t.Fatalf("disabled query token status = %d", rr.Code)
	}

	cfg.AllowQueryToken = true
	h = NewHandler(cfg, &fakeDawarich{}, nil).Routes()
	rr = doReq(h, http.MethodPost, "/owntracks?token=secret", `{"_type":"transition"}`, "")
	if rr.Code != http.StatusOK {
		t.Fatalf("enabled query token status = %d", rr.Code)
	}
}

func TestBodyErrors(t *testing.T) {
	cfg := testConfig()
	cfg.MaxBodyBytes = 4
	h := NewHandler(cfg, &fakeDawarich{}, nil).Routes()
	rr := doReq(h, http.MethodPost, "/owntracks", `{"_type":"transition"}`, "Bearer secret")
	if rr.Code != http.StatusRequestEntityTooLarge {
		t.Fatalf("oversized status = %d", rr.Code)
	}

	cfg.MaxBodyBytes = 65536
	h = NewHandler(cfg, &fakeDawarich{}, nil).Routes()
	for _, tc := range []struct {
		body string
		code int
	}{
		{"", http.StatusBadRequest},
		{"{", http.StatusBadRequest},
	} {
		rr := doReq(h, http.MethodPost, "/owntracks", tc.body, "Bearer secret")
		if rr.Code != tc.code {
			t.Fatalf("body %q status = %d", tc.body, rr.Code)
		}
	}
}

func TestNonLocationIgnored(t *testing.T) {
	fake := &fakeDawarich{}
	h := NewHandler(testConfig(), fake, nil).Routes()
	rr := doReq(h, http.MethodPost, "/owntracks", `{"_type":"transition"}`, "Bearer secret")
	if rr.Code != http.StatusOK || fake.points != 0 {
		t.Fatalf("status=%d points=%d", rr.Code, fake.points)
	}
}

func TestLocationWithoutPOIForwardsOnly(t *testing.T) {
	fake := &fakeDawarich{}
	h := NewHandler(testConfig(), fake, nil).Routes()
	rr := doReq(h, http.MethodPost, "/owntracks", location(""), "Bearer secret")
	if rr.Code != http.StatusOK || fake.points != 1 || len(fake.created) != 0 {
		t.Fatalf("status=%d points=%d created=%d", rr.Code, fake.points, len(fake.created))
	}
}

func TestLocationWithPOICreatesPlace(t *testing.T) {
	fake := &fakeDawarich{}
	h := NewHandler(testConfig(), fake, nil).Routes()
	rr := doReq(h, http.MethodPost, "/owntracks", location("Example Test Place"), "Bearer secret")
	if rr.Code != http.StatusOK || fake.points != 1 || len(fake.created) != 1 {
		t.Fatalf("status=%d points=%d created=%d", rr.Code, fake.points, len(fake.created))
	}
	if fake.created[0].Source != "manual" {
		t.Fatalf("source = %q", fake.created[0].Source)
	}
	if !strings.Contains(fake.created[0].Note, "owntracks_tst=1710000000") || !strings.Contains(fake.created[0].Note, "tid=ff") {
		t.Fatalf("note = %q", fake.created[0].Note)
	}
	if strings.Contains(fake.created[0].Note, "_type") {
		t.Fatalf("note contains raw payload: %q", fake.created[0].Note)
	}
}

func TestPOIMissingCoordinatesSkipsPlace(t *testing.T) {
	fake := &fakeDawarich{}
	h := NewHandler(testConfig(), fake, nil).Routes()
	rr := doReq(h, http.MethodPost, "/owntracks", `{"_type":"location","poi":"Somewhere"}`, "Bearer secret")
	if rr.Code != http.StatusOK || fake.points != 1 || len(fake.created) != 0 {
		t.Fatalf("status=%d points=%d created=%d", rr.Code, fake.points, len(fake.created))
	}
}

func TestDuplicateDedupe(t *testing.T) {
	cfg := testConfig()
	fake := &fakeDawarich{places: []dawarich.Place{{Name: " example   test place ", Latitude: 42.000002, Longitude: -71.000002}}}
	h := NewHandler(cfg, fake, nil).Routes()
	rr := doReq(h, http.MethodPost, "/owntracks", location("Example Test Place"), "Bearer secret")
	if rr.Code != http.StatusOK || len(fake.created) != 0 {
		t.Fatalf("near duplicate status=%d created=%d", rr.Code, len(fake.created))
	}

	fake = &fakeDawarich{places: []dawarich.Place{{Name: "Example Test Place", Latitude: 43, Longitude: -72}}}
	h = NewHandler(cfg, fake, nil).Routes()
	rr = doReq(h, http.MethodPost, "/owntracks", location("Example Test Place"), "Bearer secret")
	if rr.Code != http.StatusOK || len(fake.created) != 1 {
		t.Fatalf("far same-name status=%d created=%d", rr.Code, len(fake.created))
	}
}

func TestDawarichErrors(t *testing.T) {
	for _, tc := range []struct {
		name string
		fake *fakeDawarich
		want int
	}{
		{"points", &fakeDawarich{pointsErr: errors.New("boom")}, http.StatusBadGateway},
		{"places", &fakeDawarich{placesErr: errors.New("boom")}, http.StatusBadGateway},
		{"create", &fakeDawarich{createErr: errors.New("boom")}, http.StatusBadGateway},
	} {
		h := NewHandler(testConfig(), tc.fake, nil).Routes()
		rr := doReq(h, http.MethodPost, "/owntracks", location("Place"), "Bearer secret")
		if rr.Code != tc.want {
			t.Fatalf("%s status = %d", tc.name, rr.Code)
		}
	}
}

func TestResponsesDoNotIncludeCoordinates(t *testing.T) {
	fake := &fakeDawarich{}
	h := NewHandler(testConfig(), fake, nil).Routes()
	rr := doReq(h, http.MethodPost, "/owntracks", location("Place"), "Bearer secret")
	if bytes.Contains(rr.Body.Bytes(), []byte("42.000001")) || bytes.Contains(rr.Body.Bytes(), []byte("-71.000001")) {
		t.Fatalf("response includes coordinates: %s", rr.Body.String())
	}
}
