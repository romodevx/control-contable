//go:build integration

package loader

import (
	"crypto/sha256"
	"encoding/hex"
	"os"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/ingest"
	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/migrations"
)

func TestMain(m *testing.M) { os.Exit(pgtest.Main(m, pgtest.WithMigrator(migrations.Up))) }

func TestLoadLifecycleAndStartupFallback(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	dataset := integrationDataset()
	require.NoError(t, Load(t.Context(), owner, dataset))
	require.NoError(t, Load(t.Context(), owner, dataset), "same data is idempotent")
	changedDraft := integrationDatasetChanged()
	changedDraft.Manifest.Version = "2027.0"
	err := Load(t.Context(), owner, changedDraft)
	require.ErrorContains(t, err, "different content")
	var count int
	require.NoError(t, owner.QueryRowContext(t.Context(), "SELECT count(*) FROM corpus_passages").Scan(&count))
	assert.Equal(t, 1, count)

	bad := integrationDataset()
	bad.Passages[0].SHA256 = hashText("wrong")
	err = Load(t.Context(), owner, bad)
	require.ErrorContains(t, err, "sha256 mismatch")
	var versions int
	require.NoError(t, owner.QueryRowContext(t.Context(), "SELECT count(*) FROM corpus_versions WHERE version='2027.1'").Scan(&versions))
	assert.Zero(t, versions, "failed validation leaves no version behind")
	badURL := integrationDataset()
	badURL.Manifest.Documents[0].OfficialURL = "https://dof.gob.mx.evil.example/lisr"
	assert.ErrorContains(t, ValidateDataset(badURL), "not allow-listed")

	status := CheckStartup(t.Context(), db.Connect(t, pgtest.RoleApp), 2027, true)
	assert.Equal(t, "corpus_missing", status.Reason)
	require.NoError(t, Lifecycle(t.Context(), owner, "approve", "2027.0", "CPA-ref-2027"))
	require.NoError(t, Lifecycle(t.Context(), owner, "activate", "2027.0", ""))
	status = CheckStartup(t.Context(), db.Connect(t, pgtest.RoleApp), 2027, true)
	assert.Empty(t, status.Reason)

	loaderTx, err := owner.BeginTx(t.Context(), nil)
	require.NoError(t, err)
	_, err = loaderTx.ExecContext(t.Context(), "SET LOCAL ROLE cc_legal_loader")
	require.NoError(t, err)
	_, err = loaderTx.ExecContext(t.Context(), "UPDATE corpus_versions SET status='approved',approved_at=now(),approved_by='fake' WHERE version='2027.0'")
	assert.Error(t, err, "loader cannot approve")
	assert.NoError(t, loaderTx.Rollback())

	diff, err := CompareActive(t.Context(), owner, integrationDatasetChanged())
	require.NoError(t, err)
	assert.Equal(t, []string{"LISR:2"}, diff.Added)
	assert.Equal(t, []string{"LISR:1"}, diff.Changed)
}

func integrationDataset() Dataset {
	source := []byte("official legal source")
	text := "Artículo 1: Deducción estrictamente indispensable."
	return Dataset{Manifest: ingest.Manifest{Version: "2027.0", Documents: []ingest.DocumentManifest{{Code: "LISR", Publisher: "DOF", OfficialURL: "https://www.dof.gob.mx/lisr", DOFDate: "2026-12-01", EffectiveFrom: "2027-01-01", RetrievedAt: "2026-12-02T00:00:00Z", SHA256: hashBytes(source), PassageCount: 1}}}, Sources: map[string][]byte{"LISR": source}, Passages: []Passage{{DocumentCode: "LISR", Passage: ingest.Passage{Key: "LISR:1", Reference: "Artículo 1", Ordinal: 1, Text: text, NormalizedText: "articulo 1: deduccion estrictamente indispensable.", SHA256: hashText(text)}}}}
}

func integrationDatasetChanged() Dataset {
	d := integrationDataset()
	d.Passages = append(d.Passages, Passage{DocumentCode: "LISR", Passage: ingest.Passage{Key: "LISR:2", Reference: "Artículo 2", Ordinal: 2, Text: "Artículo 2: Texto modificado.", NormalizedText: "articulo 2: texto modificado.", SHA256: hashText("Artículo 2: Texto modificado.")}})
	d.Manifest.Documents[0].PassageCount = 2
	d.Passages[0].Text = "Artículo 1: Texto cambiado."
	d.Passages[0].NormalizedText = "articulo 1: texto cambiado."
	d.Passages[0].SHA256 = hashText(d.Passages[0].Text)
	return d
}

func hashText(s string) string  { return hashBytes([]byte(s)) }
func hashBytes(b []byte) string { h := sha256.Sum256(b); return hex.EncodeToString(h[:]) }
