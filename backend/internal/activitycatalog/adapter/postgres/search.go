package postgres

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"strings"

	activitydomain "github.com/romodevx/control-contable/backend/internal/activitycatalog/domain"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
)

// Repository searches the active economic activity catalog with PostgreSQL FTS.
type Repository struct{ maximumResults int }

var _ activitydomain.ActivitySearch = Repository{}

// NewRepository returns a search adapter with a bounded result cap of 1–100.
func NewRepository(maximumResults int) (Repository, error) {
	if maximumResults < 1 || maximumResults > 100 {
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

type pageCursor struct {
	Query string  `json:"q"`
	Rank  float64 `json:"r"`
	Code  string  `json:"c"`
}

var activityPageStatement = `WITH terms AS (
  SELECT replace(plainto_tsquery('spanish',?::text)::text,' & ',' | ')::tsquery AS query
), ranked AS (
  SELECT a.catalog_version,a.code,a.group_name,a.subgroup_name,a.description,a.includes,
    CASE WHEN ?::text='' THEN 0::real ELSE ts_rank_cd(a.tsv,t.query) END AS rank
  FROM economic_activities a
  JOIN economic_activity_catalogs c ON c.id=a.catalog_version AND c.status='active'
  CROSS JOIN terms t
  WHERE ?::text='' OR a.tsv @@ t.query
)
SELECT code,group_name,subgroup_name,description,includes,rank FROM ranked
WHERE NOT ?::boolean OR rank < ? OR (rank = ? AND code > ?)
ORDER BY rank DESC,code LIMIT ?`

type activityRow struct{ Code, GroupName, SubgroupName, Description, Includes string }

type activityPageRow struct {
	Code         string  `gorm:"column:code"`
	GroupName    string  `gorm:"column:group_name"`
	SubgroupName string  `gorm:"column:subgroup_name"`
	Description  string  `gorm:"column:description"`
	Includes     string  `gorm:"column:includes"`
	Rank         float64 `gorm:"column:rank"`
}

// SearchPage returns active catalog entries in a stable FTS-rank/code order.
func (r Repository) SearchPage(ctx context.Context, query, cursor string, limit int) (activitydomain.ActivityPage, error) {
	if limit < 1 || limit > 100 || limit > r.maximumResults {
		return activitydomain.ActivityPage{}, errors.New("invalid activity page limit")
	}
	query = activitydomain.NormalizeText(query)
	if len([]rune(query)) > 80 {
		return activitydomain.ActivityPage{}, errors.New("activity query exceeds 80 characters")
	}
	position := pageCursor{Query: query}
	if cursor != "" {
		decoded, err := base64.RawURLEncoding.DecodeString(cursor)
		if err != nil || json.Unmarshal(decoded, &position) != nil || position.Query != query || position.Code == "" {
			return activitydomain.ActivityPage{}, activitydomain.ErrInvalidCursor
		}
	}
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return activitydomain.ActivityPage{}, err
	}
	var rows []activityPageRow
	hasCursor := cursor != ""
	if err := db.Raw(activityPageStatement, query, query, query, hasCursor, position.Rank, position.Rank, position.Code, limit+1).Scan(&rows).Error; err != nil {
		return activitydomain.ActivityPage{}, fmt.Errorf("activity page search: %w", err)
	}
	more := len(rows) > limit
	if more {
		rows = rows[:limit]
	}
	page := activitydomain.ActivityPage{Items: make([]activitydomain.Activity, 0, len(rows))}
	for _, row := range rows {
		page.Items = append(page.Items, activitydomain.Activity{Code: row.Code, Group: row.GroupName, Subgroup: row.SubgroupName, Description: row.Description, Includes: row.Includes})
	}
	if more && len(rows) > 0 {
		last := rows[len(rows)-1]
		page.NextCursor, err = encodeCursor(pageCursor{Query: query, Rank: last.Rank, Code: last.Code})
		if err != nil {
			return activitydomain.ActivityPage{}, fmt.Errorf("activity page cursor: %w", err)
		}
	}
	return page, nil
}

func encodeCursor(cursor pageCursor) (string, error) {
	encoded, err := json.Marshal(cursor)
	if err != nil {
		return "", err
	}
	return base64.RawURLEncoding.EncodeToString(encoded), nil
}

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
