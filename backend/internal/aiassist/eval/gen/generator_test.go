package gen

import (
	"bytes"
	"image"
	_ "image/jpeg"
	_ "image/png"
	"testing"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/infra/upload"
	"github.com/romodevx/control-contable/backend/internal/kernel/fiscal"
)

func TestGenerateDeterministicAndTruthValid(t *testing.T) {
	first, err := Generate(42)
	if err != nil {
		t.Fatal(err)
	}
	second, err := Generate(42)
	if err != nil {
		t.Fatal(err)
	}
	if len(first) != 30 {
		t.Fatalf("Generate() cases = %d, want 30", len(first))
	}
	for i := range first {
		if first[i].ID != second[i].ID || !bytes.Equal(first[i].Document, second[i].Document) || !bytes.Equal(first[i].TruthJSON, second[i].TruthJSON) {
			t.Fatalf("case %d differs for same seed", i)
		}
		today, _ := fiscal.ParseDate("2026-12-12")
		_, warnings, failures := domain.ValidateDraft(first[i].Truth, nil, today)
		if failures != 0 {
			t.Errorf("%s truth fails validation: %d warnings=%+v raw=%+v", first[i].ID, failures, warnings, first[i].Truth)
		}
		if first[i].Extension == ".pdf" {
			if err := upload.CheckPDF(first[i].Document); err != nil {
				t.Errorf("%s PDF rejected by upload validation: %v", first[i].ID, err)
			}
		} else if _, _, err := image.Decode(bytes.NewReader(first[i].Document)); err != nil {
			t.Errorf("%s image cannot decode: %v", first[i].ID, err)
		}
	}
}
