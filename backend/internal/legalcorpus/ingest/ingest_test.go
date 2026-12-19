package ingest

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/domain"
)

func TestNormalize(t *testing.T) {
	if got := domain.NormalizeText("  ARTÍCULO\t  ÚNICO\n"); got != "articulo unico" {
		t.Fatalf("NormalizeText() = %q", got)
	}
}

func TestSplitSynthetic(t *testing.T) {
	tests := []struct {
		name, code, input string
		keys              []string
	}{
		{"article fractions", "LISR", "Artículo 27. Intro. I. Primero. II. Segundo.", []string{"LISR:27", "LISR:27:I", "LISR:27:II"}},
		{"suffix article", "LIVA", "Artículo 27-A. Texto.", []string{"LIVA:27-A"}},
		{"ordinal suffix article", "LIVA", "Artículo 1o.-A. Texto.", []string{"LIVA:1o.-A"}},
		{"bis suffix and inciso", "LISR", "Artículo 27 Bis. I. Aplica a) persona moral b) persona física.", []string{"LISR:27-Bis", "LISR:27-Bis:I", "LISR:27-Bis:I:a", "LISR:27-Bis:I:b"}},
		{"transitory", "DOF", "TRANSITORIOS\nPrimero. Entrada.\nSegundo. Vigencia.", []string{"DOF:TRANSITORIO:PRIMERO", "DOF:TRANSITORIO:SEGUNDO"}},
		{"article and transitory", "DOF", "Artículo 1. Texto.\nTRANSITORIOS\nPrimero. Vigencia.", []string{"DOF:1", "DOF:TRANSITORIO:PRIMERO"}},
		{"derogated", "CFF", "Artículo 17-K. Se deroga.", []string{"CFF:17-K"}},
		{"rmf rules", "RMF", "3.3.1.1. Regla uno.\n3.3.1.2. Regla dos.", []string{"RMF:3.3.1.1", "RMF:3.3.1.2"}},
		{"rmf annex keys", "RMF", "ANEXO 3\n3.3.1.1. Regla anexo tres.\nANEXO 7\n3.3.1.2. Regla anexo siete.", []string{"RMF:ANEXO_3:3.3.1.1", "RMF:ANEXO_7:3.3.1.2"}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := Split(tt.code, tt.input)
			if err != nil {
				t.Fatal(err)
			}
			if len(got) != len(tt.keys) {
				t.Fatalf("got keys %v", keys(got))
			}
			for i, want := range tt.keys {
				if got[i].Key != want {
					t.Errorf("key %d = %q, want %q", i, got[i].Key, want)
				}
			}
		})
	}
}

func TestFetchRejectsURLRedirectHashAndSize(t *testing.T) {
	body := []byte("official text")
	sum := fmt.Sprintf("%x", sha256.Sum256(body))
	for _, tc := range []struct {
		name, url, redirect, hash string
		max                       int64
	}{
		{"host", "https://evil.example/a", "", sum, 100},
		{"redirect", "https://dof.gob.mx/a", "https://evil.example/a", sum, 100},
		{"hash", "https://dof.gob.mx/a", "", strings.Repeat("0", 64), 100},
		{"size", "https://dof.gob.mx/a", "", sum, 2},
	} {
		t.Run(tc.name, func(t *testing.T) {
			d := Downloader{Client: fakeClient{response: Response{Body: body, FinalURL: tc.redirect}}, MaxBytes: tc.max}
			_, err := d.Fetch(context.Background(), Source{Code: "LISR", Publisher: "DOF", DOFDate: "2026-12-18", EffectiveFrom: "2026-12-19", URL: tc.url, SHA256: tc.hash})
			if err == nil {
				t.Fatal("Fetch() unexpectedly succeeded")
			}
		})
	}
}

type fakeClient struct{ response Response }

func (f fakeClient) Get(context.Context, string, int64) (Response, error) { return f.response, nil }

func TestGoldenFixturesRequireOptInAndMatch(t *testing.T) {
	if err := CheckGolden(t.TempDir(), "golden_missing", "", "", nil); err == nil {
		t.Fatal("missing golden fixture should fail")
	}
}

func TestGoldenUpdatesDisabledInCI(t *testing.T) {
	t.Setenv("LEGALCORPUS_GOLDEN_UPDATE", "1")
	t.Setenv("CI", "true")
	if err := CheckGolden(t.TempDir(), "golden_blocked", "LISR", "synthetic", []Passage{{Key: "LISR:1"}}); err == nil {
		t.Fatal("CI accepted golden update")
	}
}

func TestGoldenFullSyntheticDocuments(t *testing.T) {
	for _, tc := range []struct{ name, code string }{
		{"golden_lisr_art27_fracciones", "LISR"}, {"golden_liva_art1a_fracciones", "LIVA"},
		{"golden_cff_art17k_fracciones", "CFF"}, {"golden_transitorios_decreto", "DOF"},
		{"golden_derogado_reformed", "CFF"}, {"golden_rmf_reglas_anexos", "RMF"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			input, err := os.ReadFile("testdata/" + tc.name + ".txt")
			if err != nil {
				t.Fatal(err)
			}
			got, err := Split(tc.code, string(input))
			if err != nil {
				t.Fatal(err)
			}
			if err := CheckGolden("testdata", tc.name, tc.code, string(input), got); err != nil {
				t.Fatal(err)
			}
		})
	}
}

func TestExtractHTMLAndWriteDeterministicManifest(t *testing.T) {
	text, err := (TextExtractor{}).Extract([]byte("<html><body><p>Artículo 1. Ley &amp; texto.</p></body></html>"), "text/html")
	if err != nil || !strings.Contains(text, "Ley & texto") {
		t.Fatalf("extract HTML = %q, %v", text, err)
	}
	passages, err := Split("LISR", "Artículo 1. Texto.")
	if err != nil {
		t.Fatal(err)
	}
	sources := []Source{{Code: "LISR", Publisher: "DOF", URL: "https://dof.gob.mx/x", SHA256: strings.Repeat("a", 64), DOFDate: "2026-12-18", EffectiveFrom: "2026-12-19"}}
	dir := t.TempDir()
	if err := WriteOutput(dir, "2026.1", "2026-12-19T00:00:00Z", sources, map[string][]Passage{"LISR": passages}); err != nil {
		t.Fatal(err)
	}
	first, err := os.ReadFile(filepath.Join(dir, "manifest.json")) // #nosec G304 -- dir is a per-test TempDir.
	if err != nil {
		t.Fatal(err)
	}
	var manifest Manifest
	if err := json.Unmarshal(first, &manifest); err != nil {
		t.Fatal(err)
	}
	if manifest.TotalTokenEstimate == 0 || manifest.Documents[0].PassageCount != 1 || manifest.Documents[0].EffectiveFrom != "2026-12-19" || manifest.Documents[0].RetrievedAt == "" {
		t.Fatalf("unexpected manifest: %+v", manifest)
	}
	if err := WriteOutput(dir, "2026.1", "2026-12-19T00:00:00Z", sources, map[string][]Passage{"LISR": passages}); err != nil {
		t.Fatal(err)
	}
	second, err := os.ReadFile(filepath.Join(dir, "manifest.json")) // #nosec G304 -- dir is a per-test TempDir.
	if err != nil {
		t.Fatal(err)
	}
	if string(first) != string(second) {
		t.Fatal("manifest output is not deterministic")
	}
}

func TestTextExtractorRejectsPDFWithoutApprovedAdapter(t *testing.T) {
	if _, err := (TextExtractor{}).Extract([]byte("%PDF-1.7"), "application/pdf"); err == nil {
		t.Fatal("PDF should require an approved extractor")
	}
}

func keys(passages []Passage) []string {
	out := make([]string, len(passages))
	for i, p := range passages {
		out[i] = p.Key
	}
	return out
}
