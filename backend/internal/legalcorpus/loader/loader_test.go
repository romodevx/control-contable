package loader

import (
	"crypto/sha256"
	"encoding/hex"
	"strings"
	"testing"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/ingest"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/refs"
)

func TestValidateDatasetRejectsTamperingAndBadMetadata(t *testing.T) {
	good := fixtureDataset()
	tests := []struct {
		name, wantErr string
		mutate        func(*Dataset)
	}{
		{"document hash", "document source sha256 mismatch", func(d *Dataset) { d.Manifest.Documents[0].SHA256 = hash("wrong") }},
		{"passage hash", "passage content sha256 mismatch", func(d *Dataset) { d.Passages[0].SHA256 = hash("wrong") }},
		{"normalization", "normalized_text mismatch", func(d *Dataset) { d.Passages[0].NormalizedText = "untrusted" }},
		{"official url", "not allow-listed", func(d *Dataset) { d.Manifest.Documents[0].OfficialURL = "https://sat.gob.mx.evil.example/x" }},
		{"passage count", "passage count mismatch", func(d *Dataset) { d.Manifest.Documents[0].PassageCount++ }},
		{"passage key prefix", "invalid passage metadata", func(d *Dataset) { d.Passages[0].Key = "CFF:1" }},
		{"rehashed passage tampering", "do not match source-derived passage", func(d *Dataset) {
			d.Passages[0].Text = "Artículo 1: Texto alterado y vuelto a firmar."
			d.Passages[0].NormalizedText = "articulo 1: texto alterado y vuelto a firmar."
			d.Passages[0].SHA256 = hash(d.Passages[0].Text)
		}},
		{"tampered source bytes", "document source sha256 mismatch", func(d *Dataset) { d.Sources["LISR"] = []byte("tampered official source") }},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			data := cloneDataset(good)
			tt.mutate(&data)
			err := ValidateDataset(data)
			if err == nil {
				t.Fatal("ValidateDataset() accepted invalid dataset")
			}
			if !strings.Contains(err.Error(), tt.wantErr) {
				t.Fatalf("err = %v, want it to mention %q", err, tt.wantErr)
			}
		})
	}
}

func TestValidateDatasetAcceptsValidDataset(t *testing.T) {
	if err := ValidateDataset(fixtureDataset()); err != nil {
		t.Fatalf("ValidateDataset(): %v", err)
	}
}

func TestContentDigestIsCanonicalAndBindsDocumentsPassagesAndRefs(t *testing.T) {
	dataset := fixtureDataset()
	dataset.RuleRefs = []refs.Entry{{RegimeCode: "612", PersonType: "fisica", Category: "papeleria", Keys: []string{"LISR:1"}, Confidence: refs.Confidence}}
	first, err := ContentDigest(dataset)
	if err != nil {
		t.Fatal(err)
	}
	reordered := cloneDataset(dataset)
	reordered.RuleRefs[0].Keys = []string{"LISR:1"}
	second, err := ContentDigest(reordered)
	if err != nil {
		t.Fatal(err)
	}
	if first != second {
		t.Fatalf("canonical digest changed for equivalent content: %s != %s", first, second)
	}
	reordered.Passages[0].Text += " extra"
	third, err := ContentDigest(reordered)
	if err != nil {
		t.Fatal(err)
	}
	if first == third {
		t.Fatal("digest did not change after passage content changed")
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

func TestCompareRuleRefsReportsAddedAndRemovedKeys(t *testing.T) {
	old := []refs.Entry{{RegimeCode: "612", PersonType: "fisica", Category: "papeleria", Keys: []string{"LISR:103"}}}
	current := []refs.Entry{{RegimeCode: "612", PersonType: "fisica", Category: "papeleria", Keys: []string{"LISR:103:I", "LISR:103"}}}
	added, removed := CompareRuleRefs(old, current)
	if len(added) != 1 || added[0] != "612/fisica/papeleria/LISR:103:I" {
		t.Fatalf("added = %v, want one newly added fraction ref", added)
	}
	if len(removed) != 0 {
		t.Fatalf("removed = %v, want none", removed)
	}
}

func fixtureDataset() Dataset {
	text := "Artículo 1: Deducción válida."
	body := []byte(text)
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
	sources := make(map[string][]byte, len(d.Sources))
	for code, source := range d.Sources {
		sources[code] = append([]byte(nil), source...)
	}
	d.Sources = sources
	return d
}

func hash(s string) string {
	h := sha256.Sum256([]byte(s))
	return hex.EncodeToString(h[:])
}
