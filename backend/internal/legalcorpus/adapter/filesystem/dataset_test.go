package filesystem

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"os"
	"path/filepath"
	"testing"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/ingest"
)

func TestReadDatasetRejectsUnknownJSONLFields(t *testing.T) {
	dir := t.TempDir()
	source := []byte("official source")
	passage := ingest.Passage{
		Key: "LISR:1", Reference: "Artículo 1", Ordinal: 1,
		Text: "Artículo 1: Deducción válida.", NormalizedText: "articulo 1: deduccion valida.",
		SHA256: sha256Hex([]byte("Artículo 1: Deducción válida.")),
	}
	row, err := json.Marshal(passage)
	if err != nil {
		t.Fatal(err)
	}
	var fields map[string]any
	if err := json.Unmarshal(row, &fields); err != nil {
		t.Fatal(err)
	}
	fields["unexpected"] = true
	row, err = json.Marshal(fields)
	if err != nil {
		t.Fatal(err)
	}
	manifest := ingest.Manifest{Version: "2027.0", Documents: []ingest.DocumentManifest{{
		Code: "LISR", Publisher: "DOF", OfficialURL: "https://www.dof.gob.mx/lisr",
		DOFDate: "2026-12-01", EffectiveFrom: "2027-01-01", RetrievedAt: "2026-12-02T00:00:00Z",
		SHA256: sha256Hex(source), PassageCount: 1,
	}}}
	manifestBytes, err := json.Marshal(manifest)
	if err != nil {
		t.Fatal(err)
	}
	writeFile(t, filepath.Join(dir, "manifest.json"), manifestBytes)
	writeFile(t, filepath.Join(dir, "LISR.source"), source)
	writeFile(t, filepath.Join(dir, "LISR.jsonl"), append(row, '\n'))
	if _, err := ReadDataset(dir); err == nil {
		t.Fatal("ReadDataset() accepted unknown JSONL field")
	}
}

func writeFile(t *testing.T, path string, content []byte) {
	t.Helper()
	if err := os.WriteFile(path, content, 0o600); err != nil {
		t.Fatal(err)
	}
}

func sha256Hex(content []byte) string {
	hash := sha256.Sum256(content)
	return hex.EncodeToString(hash[:])
}
