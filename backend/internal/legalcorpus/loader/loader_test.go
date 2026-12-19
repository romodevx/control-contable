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
	return d
}

func hash(s string) string {
	h := sha256.Sum256([]byte(s))
	return hex.EncodeToString(h[:])
}
