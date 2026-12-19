package postgres

import (
	"context"
	"errors"
	"fmt"
	"strings"

	activitydomain "github.com/romodevx/control-contable/backend/internal/activitycatalog/domain"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
)

// Repository searches the active economic activity catalog with PostgreSQL FTS.
type Repository struct{ maximumResults int }

var _ activitydomain.ActivitySearch = Repository{}

// NewRepository returns a search adapter with a bounded result cap of 1–30.
func NewRepository(maximumResults int) (Repository, error) {
	if maximumResults < 1 || maximumResults > activitydomain.MaxSearchResults {
		return Repository{}, errors.New("invalid activity search limit")
	}
	return Repository{maximumResults: maximumResults}, nil
}

var activitySearchStatement = `WITH matches AS MATERIALIZED (
  SELECT a.catalog_version,a.code,a.tsv FROM economic_activities a
  JOIN economic_activity_catalogs active_catalog ON active_catalog.id=a.catalog_version AND active_catalog.status='active'
  WHERE a.tsv @@ replace(plainto_tsquery('spanish',?::text)::text,' & ',' | ')::tsquery
)
SELECT a.code,a.group_name,a.subgroup_name,a.description,a.includes
FROM matches m JOIN economic_activities a USING(catalog_version,code)
JOIN economic_activity_catalogs c ON c.id=a.catalog_version
WHERE c.status='active'
ORDER BY ts_rank_cd(m.tsv,replace(plainto_tsquery('spanish',?::text)::text,' & ',' | ')::tsquery) DESC,a.code
LIMIT ?`

type activityRow struct{ Code, GroupName, SubgroupName, Description, Includes string }

// TopN returns matching activities from the active catalog, ranked by FTS relevance.
func (r Repository) TopN(ctx context.Context, query string, n int) ([]activitydomain.Activity, error) {
	if n < 1 || n > r.maximumResults {
		return nil, errors.New("invalid activity search limit")
	}
	query = activitydomain.NormalizeText(query)
	if strings.TrimSpace(query) == "" {
		return []activitydomain.Activity{}, nil
	}
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return nil, err
	}
	var rows []activityRow
	if err := db.Raw(activitySearchStatement, query, query, n).Scan(&rows).Error; err != nil {
		return nil, fmt.Errorf("activity search: %w", err)
	}
	results := make([]activitydomain.Activity, 0, len(rows))
	for _, row := range rows {
		results = append(results, activitydomain.Activity{Code: row.Code, Group: row.GroupName, Subgroup: row.SubgroupName, Description: row.Description, Includes: row.Includes})
	}
	return results, nil
}
