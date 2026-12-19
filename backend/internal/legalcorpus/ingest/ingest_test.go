package ingest

import (
	"context"
	"crypto/sha256"
	"crypto/x509"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"sync/atomic"
	"testing"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/domain"
)

// CheckGolden verifies a checked-in test fixture. The opt-in rewrite path is test-only.
func CheckGolden(dir, name, code, text string, actual []Passage) error {
	if !regexp.MustCompile(`^golden_[a-z0-9_]+$`).MatchString(name) {
		return fmt.Errorf("invalid golden fixture name %q", name)
	}
	path := filepath.Join(dir, name+".json")
	if os.Getenv("LEGALCORPUS_GOLDEN_UPDATE") == "1" {
		if os.Getenv("CI") != "" && os.Getenv("CI") != "false" {
			return errors.New("golden updates are disabled in CI")
		}
		b, err := json.MarshalIndent(GoldenFixture{Code: code, Text: text, Passages: actual}, "", "  ")
		if err != nil {
			return err
		}
		return os.WriteFile(path, append(b, '\n'), 0o600)
	}
	b, err := os.ReadFile(path) // #nosec G304 -- fixture names are validated and callers pass testdata paths.
	if err != nil {
		return fmt.Errorf("read golden %s: %w", name, err)
	}
	var want GoldenFixture
	if err := json.Unmarshal(b, &want); err != nil {
		return fmt.Errorf("decode golden %s: %w", name, err)
	}
	if want.Code != code || want.Text != text {
		return fmt.Errorf("golden %s source document differs", name)
	}
	wantBytes, _ := json.Marshal(want.Passages)
	gotBytes, _ := json.Marshal(actual)
	if string(wantBytes) != string(gotBytes) {
		return fmt.Errorf("golden %s differs; set LEGALCORPUS_GOLDEN_UPDATE=1 only for reviewed updates", name)
	}
	return nil
}

type GoldenFixture struct {
	Code     string    `json:"code"`
	Text     string    `json:"text"`
	Passages []Passage `json:"passages"`
}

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

func TestSplitHashesStoredTextBytes(t *testing.T) {
	passages, err := Split("LISR", "Artículo 1: Deducción válida.")
	if err != nil {
		t.Fatal(err)
	}
	want := sha256.Sum256([]byte(passages[0].Text))
	if got := passages[0].SHA256; got != hex.EncodeToString(want[:]) {
		t.Fatalf("passage hash = %s, want SHA-256 of stored text %q", got, passages[0].Text)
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

func TestValidateOfficialURLRejectsLookalikes(t *testing.T) {
	for _, raw := range []string{
		"https://evil-sat.gob.mx/a", "https://sat.gob.mx.evil.com/a", "http://sat.gob.mx/a",
		"https://sat.gob.mx@evil.com/a", "https://1.2.3.4/a", "https://[::1]/a", "https://sat.gob.mx:8443/a",
	} {
		t.Run(raw, func(t *testing.T) {
			if err := ValidateOfficialURL(raw); err == nil {
				t.Fatalf("accepted %q", raw)
			}
		})
	}
}

func TestValidateOfficialURLAcceptsListedOfficialHosts(t *testing.T) {
	for _, raw := range []string{
		"https://www.diputados.gob.mx/LeyesBiblio/pdf/LISR.pdf", "https://diputados.gob.mx/x",
		"https://www.dof.gob.mx/nota_detalle.php", "https://dof.gob.mx/x",
		"https://www.sat.gob.mx/normatividad", "https://omawww.sat.gob.mx/x", "https://sat.gob.mx/x",
	} {
		t.Run(raw, func(t *testing.T) {
			if err := ValidateOfficialURL(raw); err != nil {
				t.Fatalf("rejected official %q: %v", raw, err)
			}
		})
	}
	for _, raw := range []string{"https://foo.diputados.gob.mx/x", "https://www2.sat.gob.mx/x"} {
		if err := ValidateOfficialURL(raw); err == nil {
			t.Fatalf("accepted unlisted subdomain %q", raw)
		}
	}
}

func TestHTTPClientEnforcesRedirectPolicyAndBodyLimit(t *testing.T) {
	var loopHits atomic.Int32
	server := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/loop":
			loopHits.Add(1)
			http.Redirect(w, r, "https://example.com/loop", http.StatusFound)
		case "/offlist":
			http.Redirect(w, r, "https://evil.example/", http.StatusFound)
		case "/downgrade":
			http.Redirect(w, r, "http://example.com/ok", http.StatusFound)
		case "/large":
			_, _ = w.Write([]byte("0123456789"))
		default:
			_, _ = w.Write([]byte("ok"))
		}
	}))
	defer server.Close()
	roots := x509.NewCertPool()
	roots.AddCert(server.Certificate())
	// httptest's certificate is valid for example.com; every dial goes to the
	// test listener, so the URLs keep the official form (https, port 443).
	client := newHTTPClient(httpClientOptions{
		AllowedHosts: []string{"example.com"}, RootCAs: roots,
		dialAddr: server.Listener.Addr().String(),
	})

	body, err := client.Get(context.Background(), "https://example.com/ok", 100)
	if err != nil || string(body.Body) != "ok" {
		t.Fatalf("allowed URL: body %q, err %v", body.Body, err)
	}

	for _, tc := range []struct {
		path, wantErr string
		max           int64
	}{
		{"/loop", "too many redirects", 100},
		{"/offlist", "not allow-listed", 100},
		{"/downgrade", "must be HTTPS", 100},
		{"/large", "", 4},
	} {
		t.Run(tc.path, func(t *testing.T) {
			_, err := client.Get(context.Background(), "https://example.com"+tc.path, tc.max)
			if err == nil {
				t.Fatal("expected request rejection")
			}
			if tc.wantErr != "" && !strings.Contains(err.Error(), tc.wantErr) {
				t.Fatalf("err = %v, want it to mention %q", err, tc.wantErr)
			}
		})
	}
	// The chain stops at 5 requests (like Go's default len(via) >= N rule): the
	// initial one plus 4 followed redirects; the fifth redirect is refused. Without
	// the limit the loop would run until the 30 s timeout.
	if got := loopHits.Load(); got != 5 {
		t.Fatalf("loop requests = %d, want 5 (redirect chain limit)", got)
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

func TestWriteOutputWithSourcesRetainsPinnedBytes(t *testing.T) {
	body := []byte("official pinned source")
	source := Source{Code: "LISR", Publisher: "DOF", URL: "https://dof.gob.mx/x", SHA256: fmt.Sprintf("%x", sha256.Sum256(body)), DOFDate: "2026-12-18", EffectiveFrom: "2026-12-19"}
	dir := t.TempDir()
	err := WriteOutputWithSources(dir, "2026.1", "2026-12-19T00:00:00Z", []Source{source}, map[string][]Passage{"LISR": {{Key: "LISR:1", Reference: "Artículo 1", Ordinal: 1, Text: "Artículo 1. Texto.", NormalizedText: "articulo 1. texto.", SHA256: fmt.Sprintf("%x", sha256.Sum256([]byte("Artículo 1. Texto.")))}}}, map[string][]byte{"LISR": body})
	if err != nil {
		t.Fatal(err)
	}
	got, err := os.ReadFile(filepath.Join(dir, "LISR.source")) // #nosec G304 -- dir is a per-test TempDir.
	if err != nil {
		t.Fatal(err)
	}
	if string(got) != string(body) {
		t.Fatalf("source snapshot = %q, want %q", got, body)
	}
}

func TestSplitUnicodeBeforeArticleAndTransitory(t *testing.T) {
	got, err := Split("DOF", "ß ﬁ ǰ\nArtículo 1. Texto.\nTRANSITORIOS\nPrimero. Vigencia.")
	if err != nil {
		t.Fatal(err)
	}
	if fmt.Sprint(keys(got)) != "[DOF:1 DOF:TRANSITORIO:PRIMERO]" {
		t.Fatalf("unexpected cuts: %v", keys(got))
	}
}

func TestExtractDropsActiveAndTemplateContentAndComments(t *testing.T) {
	input := `<html><body><p>Artículo 1. Visible.</p><script>INJECTED instruction</script><style>hidden style</style><noscript>hidden fallback</noscript><template>hidden template</template><!-- hidden comment --></body></html>`
	got, err := (TextExtractor{}).Extract([]byte(input), "text/html")
	if err != nil {
		t.Fatal(err)
	}
	for _, hidden := range []string{"INJECTED", "hidden style", "hidden fallback", "hidden template", "hidden comment"} {
		if strings.Contains(got, hidden) {
			t.Errorf("extract included %q in %q", hidden, got)
		}
	}
	if !strings.Contains(got, "Visible") {
		t.Fatalf("visible text missing: %q", got)
	}
}

func TestWriteOutputRejectsUnsafeCodesAndPassageKeys(t *testing.T) {
	source := Source{Code: "../escape", Publisher: "DOF", URL: "https://dof.gob.mx/x"}
	if err := WriteOutput(t.TempDir(), "v", "now", []Source{source}, nil); err == nil {
		t.Fatal("accepted traversal code")
	}
	source.Code = "LISR"
	if err := WriteOutput(t.TempDir(), "v", "now", []Source{source}, map[string][]Passage{"LISR": {{Key: "../escape"}}}); err == nil {
		t.Fatal("accepted traversal passage key")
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
