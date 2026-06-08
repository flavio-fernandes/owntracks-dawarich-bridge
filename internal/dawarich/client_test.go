package dawarich

import (
	"encoding/json"
	"testing"
)

func TestParsePlacesShapes(t *testing.T) {
	for _, raw := range []string{
		`[{"name":"Home","latitude":42,"longitude":-71}]`,
		`{"places":[{"name":"Home","latitude":42,"longitude":-71}]}`,
		`{"data":[{"name":"Home","latitude":42,"longitude":-71}]}`,
	} {
		places, err := parsePlaces(json.RawMessage(raw))
		if err != nil {
			t.Fatalf("parsePlaces(%s): %v", raw, err)
		}
		if len(places) != 1 || places[0].Name != "Home" {
			t.Fatalf("places = %#v", places)
		}
	}
}
