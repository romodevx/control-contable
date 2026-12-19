//go:build integration

package refs

import (
	"encoding/json"
	"os"
	"reflect"
	"testing"

	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/migrations"
)

func TestMain(m *testing.M) { os.Exit(pgtest.Main(m, pgtest.WithMigrator(migrations.Up))) }

func TestCommittedSeedMatchesMigratedCatalog(t *testing.T) {
	database := pgtest.NewDatabase(t)
	db := database.Connect(t, pgtest.RoleOwner)
	generated, err := GenerateCatalog(t.Context(), db)
	if err != nil {
		t.Fatal(err)
	}
	committed, err := ReadSeed()
	if err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(generated, committed) {
		want, _ := json.Marshal(committed)
		got, _ := json.Marshal(generated)
		t.Fatalf("committed rule_refs.json is stale; regenerate it\ncommitted: %s\ngenerated: %s", want, got)
	}
}
