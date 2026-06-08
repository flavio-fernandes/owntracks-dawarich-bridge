package geo

import "testing"

func TestHaversineMeters(t *testing.T) {
	got := HaversineMeters(40.7128, -74.0060, 34.0522, -118.2437)
	if got < 3930000 || got > 3950000 {
		t.Fatalf("NYC to LA distance = %f meters, want about 3,944 km", got)
	}

	if got := HaversineMeters(42, -71, 42, -71); got != 0 {
		t.Fatalf("same point distance = %f, want 0", got)
	}
}
