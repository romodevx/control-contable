package usecase_test

import (
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// tfEvent is an event the Terraform metrics and alerts match on jsonPayload.event.
var tfEvent = regexp.MustCompile(`(?m)^\s*event\s*=\s*"([a-z_]+)"`)

// Every event the subscriptions alerts match is a string the backend writes (M7-4.5):
// a renamed log line would otherwise silence its alert without failing anything.
func TestMonitoringEventsAreWrittenByTheBackend(t *testing.T) {
	tf, err := os.ReadFile(filepath.Join("..", "..", "..", "..", "infra", "gcp", "modules", "app", "monitoring_subscriptions.tf"))
	require.NoError(t, err)
	matches := tfEvent.FindAllStringSubmatch(string(tf), -1)
	require.NotEmpty(t, matches)

	var source strings.Builder
	// The module's production code (internal/subscriptions) writes every alerted line.
	require.NoError(t, filepath.WalkDir(filepath.Join("..", ".."), func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() || !strings.HasSuffix(path, ".go") || strings.HasSuffix(path, "_test.go") {
			return err
		}
		body, err := os.ReadFile(path) //nolint:gosec // G122: a path walked under this module
		source.Write(body)
		return err
	}))
	for _, m := range matches {
		assert.Truef(t, strings.Contains(source.String(), `"`+m[1]+`"`), "no backend log line writes event %q", m[1])
	}
}
