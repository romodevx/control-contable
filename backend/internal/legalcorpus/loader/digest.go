package loader

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"sort"
	"time"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/ingest"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/refs"
)

type digestDocument struct {
	Code, Publisher, DOFDate, EffectiveFrom, OfficialURL, SourceSHA256 string
	RetrievedAtMicroseconds                                            int64
}

type digestPassage struct {
	DocumentCode, Key, Reference, Text, NormalizedText, SHA256 string
	Ordinal                                                    int
}

type digestRef struct {
	RegimeCode, PersonType, Category, PassageKey, Confidence string
}

type digestContent struct {
	Documents []digestDocument
	Passages  []digestPassage
	Refs      []digestRef
}

// ContentDigest returns a stable SHA-256 over canonical document, passage and ref content.
func ContentDigest(dataset Dataset) (string, error) {
	documents := make([]digestDocument, 0, len(dataset.Manifest.Documents))
	for _, document := range dataset.Manifest.Documents {
		retrievedAt, err := time.Parse(time.RFC3339Nano, document.RetrievedAt)
		if err != nil {
			return "", err
		}
		documents = append(documents, digestDocument{Code: document.Code, Publisher: document.Publisher, DOFDate: document.DOFDate,
			EffectiveFrom: document.EffectiveFrom, OfficialURL: document.OfficialURL, SourceSHA256: document.SHA256,
			RetrievedAtMicroseconds: retrievedAt.UTC().Round(time.Microsecond).UnixMicro()})
	}
	sort.Slice(documents, func(i, j int) bool { return documents[i].Code < documents[j].Code })
	passages := make([]digestPassage, 0, len(dataset.Passages))
	for _, passage := range dataset.Passages {
		passages = append(passages, digestPassage{passage.DocumentCode, passage.Key, passage.Reference, passage.Text,
			passage.NormalizedText, passage.SHA256, passage.Ordinal})
	}
	sort.Slice(passages, func(i, j int) bool {
		if passages[i].DocumentCode != passages[j].DocumentCode {
			return passages[i].DocumentCode < passages[j].DocumentCode
		}
		if passages[i].Ordinal != passages[j].Ordinal {
			return passages[i].Ordinal < passages[j].Ordinal
		}
		return passages[i].Key < passages[j].Key
	})
	refs := make([]digestRef, 0)
	for _, entry := range dataset.RuleRefs {
		for _, key := range entry.Keys {
			refs = append(refs, digestRef{entry.RegimeCode, entry.PersonType, entry.Category, key, entry.Confidence})
		}
	}
	sort.Slice(refs, func(i, j int) bool {
		a, b := refs[i], refs[j]
		if a.RegimeCode != b.RegimeCode {
			return a.RegimeCode < b.RegimeCode
		}
		if a.PersonType != b.PersonType {
			return a.PersonType < b.PersonType
		}
		if a.Category != b.Category {
			return a.Category < b.Category
		}
		if a.PassageKey != b.PassageKey {
			return a.PassageKey < b.PassageKey
		}
		return a.Confidence < b.Confidence
	})
	return canonicalDigest(documents, passages, refs)
}

// CanonicalRowsDigest hashes rows read from storage using the same canonical form as ContentDigest.
func CanonicalRowsDigest(documents []ingest.DocumentManifest, passages []Passage, ruleRefs []refs.Entry) (string, error) {
	return ContentDigest(Dataset{Manifest: ingest.Manifest{Documents: documents}, Passages: passages, RuleRefs: ruleRefs})
}

func canonicalDigest(documents []digestDocument, passages []digestPassage, refs []digestRef) (string, error) {
	encoded, err := json.Marshal(digestContent{Documents: documents, Passages: passages, Refs: refs})
	if err != nil {
		return "", err
	}
	sum := sha256.Sum256(encoded)
	return hex.EncodeToString(sum[:]), nil
}
