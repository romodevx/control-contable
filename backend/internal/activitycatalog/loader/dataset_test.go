package loader

import (
	"crypto/sha256"
	"encoding/hex"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestValidateDataset_acceptsSyntheticCatalogAndHints(t *testing.T) {
	data := syntheticDataset()
	require.NoError(t, ValidateDataset(data))
	digest, err := ContentDigest(data)
	require.NoError(t, err)
	assert.Len(t, digest, 64)
	assert.Equal(t, digest, mustDigest(t, data))
}

func TestValidateDataset_rejectsMalformedOrDuplicateCodes(t *testing.T) {
	for name, mutate := range map[string]func(*Dataset){
		"malformed code": func(d *Dataset) { d.Activities[0].Code = "1-2" },
		"duplicate code": func(d *Dataset) { d.Activities = append(d.Activities, d.Activities[0]) },
	} {
		t.Run(name, func(t *testing.T) {
			data := syntheticDataset()
			mutate(&data)
			assert.Error(t, ValidateDataset(data))
		})
	}
}

func TestValidateDataset_rejectsUnknownGroupCategoryAndNonOfficialSource(t *testing.T) {
	tests := map[string]func(*Dataset){
		"unknown group":         func(d *Dataset) { d.Hints[0].GroupName = "missing" },
		"invalid category code": func(d *Dataset) { d.Hints[0].CategoryCode = "Not-A-Category" },
		"unlisted host":         func(d *Dataset) { d.Manifest.OfficialURL = "https://example.com/anexo6.pdf" },
		"invalid digest":        func(d *Dataset) { d.Manifest.SourceSHA256 = "bad" },
	}
	for name, mutate := range tests {
		t.Run(name, func(t *testing.T) {
			data := syntheticDataset()
			mutate(&data)
			assert.Error(t, ValidateDataset(data))
		})
	}
}

func syntheticDataset() Dataset {
	source := []byte("synthetic source snapshot")
	hash := sha256.Sum256(source)
	return Dataset{
		Manifest:   Manifest{Version: "2027.0", SourceDescription: "synthetic test fixture", OfficialURL: "https://www.sat.gob.mx/anexo6.pdf", SourceSHA256: hex.EncodeToString(hash[:]), RetrievedAt: "2026-12-19"},
		Activities: []Activity{{Code: "101010", GroupName: "Agricultura", SubgroupName: "Cultivo", Description: "Cultivo de maíz", Includes: "Granos"}},
		Hints:      []Hint{{GroupName: "Agricultura", CategoryCode: "mercancia", Confidence: 0.8, Reviewed: false}},
		Source:     source,
	}
}

func mustDigest(t *testing.T, d Dataset) string {
	t.Helper()
	s, err := ContentDigest(d)
	require.NoError(t, err)
	return s
}
