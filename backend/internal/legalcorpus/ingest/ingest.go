// Package ingest contains the pure legal corpus normalization and splitting rules plus
// the ports used by the offline source downloader.
package ingest

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"html"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"time"
	"unicode"
)

// Source is the reviewed, pinned metadata for one official document.
type Source struct {
	Code          string `json:"code"`
	Publisher     string `json:"publisher"`
	URL           string `json:"official_url"`
	SHA256        string `json:"sha256"`
	DOFDate       string `json:"dof_date"`
	EffectiveFrom string `json:"effective_from"`
}

// Response is a bounded HTTP payload and its checked redirect history.
type Response struct {
	Body      []byte
	FinalURL  string
	Redirects []string
}

// Client is the network port. Implementations must enforce the supplied body limit.
type Client interface {
	Get(context.Context, string, int64) (Response, error)
}

// Downloader verifies source provenance before exposing bytes to an extractor.
type Downloader struct {
	Client   Client
	MaxBytes int64
}

// Fetch retrieves and verifies one pinned source without parsing its contents.
func (d Downloader) Fetch(ctx context.Context, source Source) ([]byte, error) {
	if d.Client == nil {
		return nil, errors.New("download client is required")
	}
	if d.MaxBytes <= 0 {
		return nil, errors.New("max download size must be positive")
	}
	if err := ValidateSource(source); err != nil {
		return nil, err
	}
	response, err := d.Client.Get(ctx, source.URL, d.MaxBytes)
	if err != nil {
		return nil, fmt.Errorf("download %s: %w", source.Code, err)
	}
	for _, hop := range append(response.Redirects, response.FinalURL) {
		if hop == "" {
			continue
		}
		if err := ValidateOfficialURL(hop); err != nil {
			return nil, fmt.Errorf("redirect rejected: %w", err)
		}
	}
	if int64(len(response.Body)) > d.MaxBytes {
		return nil, fmt.Errorf("download exceeds %d byte limit", d.MaxBytes)
	}
	actual := sha256.Sum256(response.Body)
	if !strings.EqualFold(source.SHA256, hex.EncodeToString(actual[:])) {
		return nil, fmt.Errorf("source sha256 mismatch for %s", source.Code)
	}
	return response.Body, nil
}

// ValidateSource enforces the database-compatible document metadata contract.
func ValidateSource(source Source) error {
	if !regexp.MustCompile(`^[A-Z][A-Z0-9_]{0,31}$`).MatchString(source.Code) {
		return fmt.Errorf("invalid document code %q", source.Code)
	}
	if strings.TrimSpace(source.Publisher) == "" {
		return errors.New("publisher is required")
	}
	if _, err := time.Parse("2006-01-02", source.DOFDate); err != nil {
		return fmt.Errorf("invalid DOF date %q", source.DOFDate)
	}
	if _, err := time.Parse("2006-01-02", source.EffectiveFrom); err != nil {
		return fmt.Errorf("invalid effective date %q", source.EffectiveFrom)
	}
	if len(source.SHA256) != 64 {
		return errors.New("pinned sha256 must contain 64 lowercase hexadecimal characters")
	}
	if _, err := hex.DecodeString(source.SHA256); err != nil || strings.ToLower(source.SHA256) != source.SHA256 {
		return errors.New("pinned sha256 must contain 64 lowercase hexadecimal characters")
	}
	return ValidateOfficialURL(source.URL)
}

var allowedHosts = map[string]struct{}{"sat.gob.mx": {}, "omawww.sat.gob.mx": {}, "dof.gob.mx": {}, "diputados.gob.mx": {}}

// ValidateOfficialURL accepts HTTPS URLs on the exact host allow-list.
func ValidateOfficialURL(raw string) error {
	u, err := url.Parse(raw)
	if err != nil || u.Scheme != "https" || u.User != nil || u.Hostname() == "" {
		return fmt.Errorf("official URL must be HTTPS: %q", raw)
	}
	host := strings.ToLower(strings.TrimSuffix(u.Hostname(), "."))
	if _, ok := allowedHosts[host]; !ok {
		return fmt.Errorf("official host %q is not allow-listed", host)
	}
	if u.Port() != "" && u.Port() != "443" {
		return fmt.Errorf("official URL uses unapproved port %q", u.Port())
	}
	return nil
}

// Passage is one stable, normalized legal citation unit.
type Passage struct {
	Key            string `json:"passage_key"`
	Reference      string `json:"reference"`
	Ordinal        int    `json:"ordinal"`
	Text           string `json:"text"`
	NormalizedText string `json:"normalized_text"`
	SHA256         string `json:"content_sha256"`
}

var (
	articleRE = regexp.MustCompile(`(?im)^\s*(?:art[ií]culo|art\.)\s+([0-9]+(?:[oº°]\.)?(?:-[A-Z])?(?:\s+Bis|\s+Ter|\s+Qu[aá]ter)?)\s*`)
	ruleRE    = regexp.MustCompile(`(?m)^\s*([0-9]+(?:\.[0-9]+){2,})\.?\s+`)
	annexRE   = regexp.MustCompile(`(?im)^\s*ANEXO\s+([0-9]+)\b`)
	romanRE   = regexp.MustCompile(`(?i)(?:^|\s)(I{1,3}|IV|V|VI{0,3}|IX|X)\.\s+`)
	incisoRE  = regexp.MustCompile(`(?m)(?:^|\s)([a-z])\)\s+`)
	transRE   = regexp.MustCompile(`(?im)^\s*(Primero|Segundo|Tercero|Cuarto|Quinto|Sexto|S[eé]ptimo|Octavo|Noveno|D[eé]cimo|[0-9]+)\s*\.\s*`)
	tagRE     = regexp.MustCompile(`<[^>]*>`)
)

// Normalize follows the database contract: lower-case, accent folding, collapsed
// whitespace and trimming. It intentionally does not transliterate non-Latin text.
func Normalize(text string) string {
	var b strings.Builder
	space := false
	for _, r := range strings.ToLower(text) {
		if unicode.Is(unicode.Mn, r) {
			continue
		}
		r = foldAccent(r)
		if unicode.IsSpace(r) {
			if b.Len() > 0 {
				space = true
			}
			continue
		}
		if space {
			b.WriteByte(' ')
			space = false
		}
		b.WriteRune(r)
	}
	return strings.TrimSpace(b.String())
}

func foldAccent(r rune) rune {
	switch r {
	case 'á', 'à', 'ä', 'â', 'ã', 'å':
		return 'a'
	case 'é', 'è', 'ë', 'ê':
		return 'e'
	case 'í', 'ì', 'ï', 'î':
		return 'i'
	case 'ó', 'ò', 'ö', 'ô', 'õ':
		return 'o'
	case 'ú', 'ù', 'ü', 'û':
		return 'u'
	case 'ñ':
		return 'n'
	case 'ç':
		return 'c'
	case 'ý', 'ÿ':
		return 'y'
	default:
		return r
	}
}

// Extractor converts an official source payload to text.
type Extractor interface {
	Extract([]byte, string) (string, error)
}

// TextExtractor handles HTML and plain text with the standard library. PDF decoding is
// deliberately left behind Extractor until the project selects a vetted PDF library.
type TextExtractor struct{}

// Extract returns text from a plain text or HTML payload and rejects PDF data.
func (TextExtractor) Extract(raw []byte, contentType string) (string, error) {
	s := string(raw)
	if strings.Contains(strings.ToLower(contentType), "pdf") || strings.HasPrefix(s, "%PDF-") {
		return "", errors.New("PDF extraction requires an approved extractor")
	}
	if strings.Contains(strings.ToLower(contentType), "html") || strings.Contains(strings.ToLower(s[:min(len(s), 300)]), "<html") || strings.Contains(strings.ToLower(s[:min(len(s), 300)]), "<p") {
		blockRE := regexp.MustCompile(`(?i)</(?:p|div|li|h[1-6]|tr|section|article)\s*>`)
		s = blockRE.ReplaceAllString(s, "\n")
		s = tagRE.ReplaceAllString(s, " ")
		s = html.UnescapeString(s)
	}
	return strings.TrimSpace(s), nil
}

// GoldenFixture pins a complete synthetic source document and its expected passages.
type GoldenFixture struct {
	Code     string    `json:"code"`
	Text     string    `json:"text"`
	Passages []Passage `json:"passages"`
}

// CheckGolden verifies a checked-in reviewed fixture. Updating is explicit and requires
// LEGALCORPUS_GOLDEN_UPDATE=1; ordinary test runs can never rewrite it.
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
	b, err := os.ReadFile(path) // #nosec G304 -- fixture names are validated, and callers use the package's testdata directory.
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

// DocumentManifest records source metadata and derived corpus size for one document.
type DocumentManifest struct {
	Code          string `json:"code"`
	Publisher     string `json:"publisher"`
	OfficialURL   string `json:"official_url"`
	DOFDate       string `json:"dof_date"`
	EffectiveFrom string `json:"effective_from"`
	RetrievedAt   string `json:"retrieved_at"`
	SHA256        string `json:"source_sha256"`
	PassageCount  int    `json:"passage_count"`
	TokenEstimate int    `json:"token_estimate_chars_div_4"`
}

// Manifest describes one generated corpus release and its token-size estimate.
type Manifest struct {
	Version             string             `json:"version"`
	TokenEstimateMethod string             `json:"token_estimate_method"`
	TotalTokenEstimate  int                `json:"total_token_estimate_chars_div_4"`
	Documents           []DocumentManifest `json:"documents"`
}

// WriteOutput writes a deterministic manifest and one JSONL passage file per source.
func WriteOutput(dir, version, retrievedAt string, sources []Source, passages map[string][]Passage) error {
	if err := os.MkdirAll(dir, 0o750); err != nil {
		return err
	}
	manifest := Manifest{Version: version, TokenEstimateMethod: "estimate: normalized character count divided by 4; not tokenizer measured"}
	sortedSources := append([]Source(nil), sources...)
	sort.Slice(sortedSources, func(i, j int) bool { return sortedSources[i].Code < sortedSources[j].Code })
	for _, source := range sortedSources {
		items := passages[source.Code]
		var lines strings.Builder
		chars := 0
		for _, p := range items {
			b, err := json.Marshal(p)
			if err != nil {
				return err
			}
			lines.Write(b)
			lines.WriteByte('\n')
			chars += len([]rune(p.NormalizedText))
		}
		if err := os.WriteFile(filepath.Join(dir, source.Code+".jsonl"), []byte(lines.String()), 0o600); err != nil {
			return err
		}
		estimate := (chars + 3) / 4
		manifest.Documents = append(manifest.Documents, DocumentManifest{Code: source.Code, Publisher: source.Publisher, OfficialURL: source.URL, DOFDate: source.DOFDate, EffectiveFrom: source.EffectiveFrom, RetrievedAt: retrievedAt, SHA256: source.SHA256, PassageCount: len(items), TokenEstimate: estimate})
		manifest.TotalTokenEstimate += estimate
	}
	b, err := json.MarshalIndent(manifest, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(dir, "manifest.json"), append(b, '\n'), 0o600)
}

// HTTPClient is the production network adapter, with timeout, redirect validation and size bounds.
// HTTPClient downloads official sources over TLS with redirect validation.
type HTTPClient struct{ Timeout time.Duration }

// Get applies the timeout and body limit while validating every redirect hop.
func (h HTTPClient) Get(ctx context.Context, raw string, maxBytes int64) (Response, error) {
	timeout := h.Timeout
	if timeout <= 0 {
		timeout = 30 * time.Second
	}
	var hops []string
	client := &http.Client{Timeout: timeout, CheckRedirect: func(req *http.Request, via []*http.Request) error {
		if err := ValidateOfficialURL(req.URL.String()); err != nil {
			return err
		}
		hops = append(hops, req.URL.String())
		return nil
	}}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, raw, nil)
	if err != nil {
		return Response{}, err
	}
	resp, err := client.Do(req)
	if err != nil {
		return Response{}, err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return Response{}, fmt.Errorf("unexpected HTTP status %s", resp.Status)
	}
	b, err := io.ReadAll(io.LimitReader(resp.Body, maxBytes+1))
	if err != nil {
		return Response{}, err
	}
	if int64(len(b)) > maxBytes {
		return Response{}, fmt.Errorf("response exceeds %d byte limit", maxBytes)
	}
	return Response{Body: b, FinalURL: resp.Request.URL.String(), Redirects: hops}, nil
}

// Split extracts stable article/fracción/inciso keys or RMF rule keys. Transitorios
// remain separately keyed. Paragraphs without a Roman heading stay with their article.
func Split(code, text string) ([]Passage, error) {
	code = strings.ToUpper(strings.TrimSpace(code))
	if !regexp.MustCompile(`^[A-Z][A-Z0-9_]{0,31}$`).MatchString(code) {
		return nil, fmt.Errorf("invalid document code %q", code)
	}
	text = strings.TrimSpace(text)
	transitoryAt := strings.Index(strings.ToUpper(text), "TRANSITORIOS")
	if transitoryAt > 0 && articleRE.MatchString(text[:transitoryAt]) {
		articles, err := Split(code, text[:transitoryAt])
		if err != nil {
			return nil, err
		}
		transitories, err := Split(code, text[transitoryAt:])
		if err != nil {
			return nil, err
		}
		for _, p := range transitories {
			p.Ordinal = len(articles) + 1
			articles = append(articles, p)
		}
		return articles, nil
	}
	var raw []struct{ key, ref, text string }
	appendPart := func(key, ref, body string) {
		if body = strings.TrimSpace(body); body != "" {
			raw = append(raw, struct{ key, ref, text string }{key, ref, body})
		}
	}
	switch {
	case strings.HasPrefix(code, "RMF"):
		matches := ruleRE.FindAllStringSubmatchIndex(text, -1)
		annexes := annexRE.FindAllStringSubmatchIndex(text, -1)
		for i, m := range matches {
			end := len(text)
			if i+1 < len(matches) {
				end = matches[i+1][0]
			}
			key := text[m[2]:m[3]]
			annex := ""
			for _, marker := range annexes {
				if marker[0] >= m[0] {
					break
				}
				annex = text[marker[2]:marker[3]]
			}
			passageKey, reference := code+":"+key, key
			if annex != "" {
				passageKey = code + ":ANEXO_" + annex + ":" + key
				reference = "Anexo " + annex + " regla " + key
			}
			appendPart(passageKey, reference, text[m[1]:end])
		}
	case strings.Contains(strings.ToUpper(text), "TRANSITORIOS") && !articleRE.MatchString(text):
		start := strings.Index(strings.ToUpper(text), "TRANSITORIOS") + len("TRANSITORIOS")
		section := text[start:]
		matches := transRE.FindAllStringSubmatchIndex(section, -1)
		for i, m := range matches {
			end := len(section)
			if i+1 < len(matches) {
				end = matches[i+1][0]
			}
			n := strings.ToUpper(section[m[2]:m[3]])
			appendPart(code+":TRANSITORIO:"+strings.ReplaceAll(n, " ", ""), "Transitorio "+n, section[m[0]:end])
		}
	default:
		articles := articleRE.FindAllStringSubmatchIndex(text, -1)
		for ai, a := range articles {
			end := len(text)
			if ai+1 < len(articles) {
				end = articles[ai+1][0]
			}
			article := strings.TrimSpace(text[a[2]:a[3]])
			article = regexp.MustCompile(`(?i)\s+(bis|ter|qu[aá]ter)$`).ReplaceAllString(article, "-$1")
			article = strings.ReplaceAll(article, " ", "-")
			body := text[a[0]:end]
			base := code + ":" + article
			parts := romanRE.FindAllStringSubmatchIndex(body, -1)
			if len(parts) == 0 {
				appendPart(base, "Artículo "+article, body)
				continue
			}
			appendPart(base, "Artículo "+article, body[:parts[0][0]])
			for i, p := range parts {
				stop := len(body)
				if i+1 < len(parts) {
					stop = parts[i+1][0]
				}
				roman := strings.ToUpper(body[p[2]:p[3]])
				fraction := body[p[0]:stop]
				incisos := incisoRE.FindAllStringSubmatchIndex(fraction, -1)
				if len(incisos) == 0 {
					appendPart(base+":"+roman, "Artículo "+article+" fracción "+roman, fraction)
					continue
				}
				appendPart(base+":"+roman, "Artículo "+article+" fracción "+roman, fraction[:incisos[0][0]])
				for j, in := range incisos {
					incisoEnd := len(fraction)
					if j+1 < len(incisos) {
						incisoEnd = incisos[j+1][0]
					}
					letter := strings.ToLower(fraction[in[2]:in[3]])
					appendPart(base+":"+roman+":"+letter, "Artículo "+article+" fracción "+roman+" inciso "+letter, fraction[in[0]:incisoEnd])
				}
			}
		}
	}
	passages := make([]Passage, 0, len(raw))
	for _, p := range raw {
		norm := Normalize(p.text)
		if norm == "" {
			continue
		}
		sum := sha256.Sum256([]byte(norm))
		passages = append(passages, Passage{Key: p.key, Reference: p.ref, Ordinal: len(passages) + 1, Text: strings.TrimSpace(p.text), NormalizedText: norm, SHA256: hex.EncodeToString(sum[:])})
	}
	if len(passages) == 0 {
		return nil, errors.New("no legal sections found")
	}
	return passages, nil
}
