package loader

import (
	"crypto/sha256"
	"encoding/hex"
	"testing"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/ingest"
)

func TestValidateDatasetRejectsTamperingAndBadMetadata(t *testing.T) {
	good := fixtureDataset()
	tests := []struct {
		name   string
		mutate func(*Dataset)
	}{
		{"document hash", func(d *Dataset) { d.Manifest.Documents[0].SHA256 = hash("wrong") }},
		{"passage hash", func(d *Dataset) { d.Passages[0].SHA256 = hash("wrong") }},
		{"normalization", func(d *Dataset) { d.Passages[0].NormalizedText = "untrusted" }},
		{"official url", func(d *Dataset) { d.Manifest.Documents[0].OfficialURL = "https://sat.gob.mx.evil.example/x" }},
		{"passage count", func(d *Dataset) { d.Manifest.Documents[0].PassageCount++ }},
		{"passage key prefix", func(d *Dataset) { d.Passages[0].Key = "CFF:1" }},
		{"tampered source bytes", func(d *Dataset) { d.Sources["LISR"] = []byte("tampered official source") }},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			data := cloneDataset(good)
			tt.mutate(&data)
			if err := ValidateDataset(data); err == nil {
				t.Fatal("ValidateDataset() accepted invalid dataset")
			}
		})
	}
}

func TestValidateDatasetAcceptsValidDataset(t *testing.T) {
	if err := ValidateDataset(fixtureDataset()); err != nil {
		t.Fatalf("ValidateDataset(): %v", err)
	}
}

func TestComparePassagesReportsRemovedReferenceAndOrdinalChanges(t *testing.T) {
	old := []Passage{
		{Passage: ingest.Passage{Key: "LISR:1", Reference: "Artículo 1", Ordinal: 1, SHA256: "same"}},
		{Passage: ingest.Passage{Key: "LISR:2", Reference: "Artículo 2", Ordinal: 2, SHA256: "same"}},
	}
	current := []Passage{{Passage: ingest.Passage{Key: "LISR:1", Reference: "Artículo 1 Bis", Ordinal: 3, SHA256: "same"}}}
	diff := ComparePassages(old, current)
	if len(diff.Removed) != 1 || diff.Removed[0] != "LISR:2" {
		t.Fatalf("removed = %v, want [LISR:2]", diff.Removed)
	}
	if len(diff.Changed) != 1 || diff.Changed[0] != "LISR:1" {
		t.Fatalf("changed = %v, want [LISR:1] for citation metadata changes", diff.Changed)
	}
}

func fixtureDataset() Dataset {
	body := []byte("official source")
	text := "Artículo 1: Deducción válida."
	return Dataset{
		Sources: map[string][]byte{"LISR": body},
		Manifest: ingest.Manifest{Version: "2027.0", Documents: []ingest.DocumentManifest{{
			Code: "LISR", Publisher: "DOF", OfficialURL: "https://www.dof.gob.mx/lisr",
			DOFDate: "2026-12-01", EffectiveFrom: "2027-01-01", RetrievedAt: "2026-12-02T00:00:00Z",
			SHA256: hash(string(body)), PassageCount: 1,
		}}},
		Passages: []Passage{{DocumentCode: "LISR", Key: "LISR:1", Reference: "Artículo 1", Ordinal: 1,
			Text: text, NormalizedText: "articulo 1: deduccion valida.", SHA256: hash(text)}},
	}
}

func cloneDataset(d Dataset) Dataset {
	d.Manifest.Documents = append([]ingest.DocumentManifest(nil), d.Manifest.Documents...)
	d.Passages = append([]Passage(nil), d.Passages...)
	d.Sources = make(map[string][]byte, len(d.Sources))
	for code, source := range d.Sources {
		d.Sources[code] = append([]byte(nil), source...)
	}
	return d
}

func hash(s string) string {
	h := sha256.Sum256([]byte(s))
	return hex.EncodeToString(h[:])
}
