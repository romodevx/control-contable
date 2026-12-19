// Package contentdigest hashes canonical JSON values shared by catalog loaders.
package contentdigest

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
)

// JSON returns the lowercase SHA-256 of encoding/json's deterministic encoding.
func JSON(value any) (string, error) {
	encoded, err := json.Marshal(value)
	if err != nil {
		return "", err
	}
	sum := sha256.Sum256(encoded)
	return hex.EncodeToString(sum[:]), nil
}
