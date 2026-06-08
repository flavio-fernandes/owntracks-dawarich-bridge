package bridge

import (
	"crypto/sha256"
	"crypto/subtle"
	"net/http"
	"strings"
)

func authorized(r *http.Request, cfg Config) bool {
	if cfg.AuthDisabled {
		return true
	}

	auth := r.Header.Get("Authorization")
	if strings.HasPrefix(auth, "Bearer ") && constantEqual(strings.TrimPrefix(auth, "Bearer "), cfg.BridgeToken) {
		return true
	}

	if username, password, ok := r.BasicAuth(); ok {
		userOK := constantEqual(username, cfg.BasicAuthUsername)
		passOK := constantEqual(password, cfg.BridgeToken)
		if userOK && passOK {
			return true
		}
	}

	if cfg.AllowQueryToken {
		if constantEqual(r.URL.Query().Get("token"), cfg.BridgeToken) {
			return true
		}
	}

	return false
}

// constantEqual compares strings by comparing SHA-256 digests with
// crypto/subtle. Hashing first avoids the length-dependent early return behavior
// of ConstantTimeCompare while keeping token, username, and password checks on
// the same comparison path.
func constantEqual(a, b string) bool {
	ha := sha256.Sum256([]byte(a))
	hb := sha256.Sum256([]byte(b))
	return subtle.ConstantTimeCompare(ha[:], hb[:]) == 1
}
