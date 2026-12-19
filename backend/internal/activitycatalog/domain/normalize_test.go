package domain

import (
	"testing"

	"github.com/stretchr/testify/assert"
)

func TestNormalizeTextMatchesCorpusNormalization(t *testing.T) {
	assert.Equal(t, "cultivo de cafe", NormalizeText("  Cultivo  de café\n"))
}
