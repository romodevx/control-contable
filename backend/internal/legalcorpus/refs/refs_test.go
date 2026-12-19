package refs

import (
	"reflect"
	"testing"
)

func TestParseBasis(t *testing.T) {
	tests := []struct {
		basis string
		want  []string
	}{
		{"LISR art. 27", []string{"LISR:27"}},
		{"LISR arts. 25, 103, 208", []string{"LISR:25", "LISR:103", "LISR:208"}},
		{"LISR arts. 25, 103 y 115", []string{"LISR:25", "LISR:103", "LISR:115"}},
		{"LISR arts. 25, 103, 25", []string{"LISR:25", "LISR:103"}},
		{"LISR arts. 113-A a 113-D; LIF 2026 art. 24; LIVA arts. 18-J, 18-L y 18-M", []string{"LISR:113-A", "LISR:113-B", "LISR:113-C", "LISR:113-D", "LIF:24", "LIVA:18-J", "LIVA:18-L", "LIVA:18-M"}},
		{"LISR art. 27 fr. III", []string{"LISR:27"}},
		{"RLISR art. 1", []string{"RLISR:1"}},
		{"LISR arts. 206-208", []string{"LISR:206", "LISR:207", "LISR:208"}},
	}
	for _, tt := range tests {
		t.Run(tt.basis, func(t *testing.T) {
			got, err := ParseBasis(tt.basis)
			if err != nil {
				t.Fatal(err)
			}
			if !reflect.DeepEqual(got, tt.want) {
				t.Fatalf("ParseBasis(%q) = %v, want %v", tt.basis, got, tt.want)
			}
		})
	}
}

func TestParseBasisRejectsUnparsedText(t *testing.T) {
	if _, err := ParseBasis("LISR Título IV"); err == nil {
		t.Fatal("ParseBasis accepted a basis without article keys")
	}
}

func TestResolvesArticleAndFractionKeys(t *testing.T) {
	passages := []string{"LISR:27:I", "LISR:27:II", "LISR:28"}
	for _, key := range []string{"LISR:27", "LISR:27:I"} {
		if !Resolves(key, passages) {
			t.Errorf("Resolves(%q) = false", key)
		}
	}
	for _, key := range []string{"LISR:29", "LISR:27:III", "LISR:2"} {
		if Resolves(key, passages) {
			t.Errorf("Resolves(%q) = true", key)
		}
	}
}

func TestCommittedSeedKeysUseAllowedDocumentCodes(t *testing.T) {
	seed, err := ReadSeed()
	if err != nil {
		t.Fatal(err)
	}
	if len(seed.Entries) == 0 {
		t.Fatal("committed seed has no catalog rules")
	}
	if err := ValidateSeed(seed); err != nil {
		t.Fatal(err)
	}
}

func TestValidateSeedRejectsDocumentOutsideIngestAllowList(t *testing.T) {
	seed := Seed{Status: "draft", Notice: "requires CPA sign-off at LG-4.4", Entries: []Entry{{
		RegimeCode: "612", PersonType: "fisica", Category: "papeleria", Keys: []string{"LIF:24"},
		BasisText: "LIF 2026 art. 24", Confidence: Confidence, Source: SourceDescription,
	}}}
	if err := ValidateSeed(seed); err == nil {
		t.Fatal("ValidateSeed accepted document code outside ingest source allow-list")
	}
}

func TestTranscribeKeepsUntranscribableFragmentsVisible(t *testing.T) {
	tests := []struct {
		basis        string
		wantKeys     []string
		wantUnmapped []string
	}{
		{"LISR arts. 54 y 135; LIF 2026 art. 24", []string{"LISR:54", "LISR:135"}, []string{"LIF:24 (law not among the corpus sources)"}},
		{"LISR Título V", []string{}, []string{"LISR Título V (not an article reference)"}},
		{"Catálogo c_RegimenFiscal (SAT, CFDI 4.0)", []string{}, []string{"Catálogo c_RegimenFiscal (SAT, CFDI 4.0) (not an article reference)"}},
		{"LISR art. 141 y siguientes", []string{}, []string{"LISR art. 141 y siguientes (not an article reference)"}},
		{"LISR arts. 25, 103, 115", []string{"LISR:25", "LISR:103", "LISR:115"}, nil},
	}
	for _, tt := range tests {
		keys, unmapped := Transcribe(tt.basis)
		if !reflect.DeepEqual(keys, tt.wantKeys) || !reflect.DeepEqual(unmapped, tt.wantUnmapped) {
			t.Errorf("Transcribe(%q) = %v, %v; want %v, %v", tt.basis, keys, unmapped, tt.wantKeys, tt.wantUnmapped)
		}
	}
}
