// Package postgres implements legal corpus search with PostgreSQL full-text search.
package postgres

import (
	"context"
	"fmt"
	"strings"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/domain"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
)

// searchStatement ranks passages that match ANY query lexeme: retrieval runs
// over free text (expense description, category, activity label), so an
// all-terms match would almost never find candidates. plainto_tsquery emits
// only quoted lexemes joined by " & ", so swapping the operator for " | " is
// safe. The MATERIALIZED match step drives the lookup through the GIN index on
// search_vector, whatever the version/document statistics say; the join then
// keeps only the active version's passages. O(m log m) in the m
// matching passages for the sort, bounded by the corpus size.
const searchStatement = `WITH matches AS MATERIALIZED (
	SELECT p.id, p.document_id, p.search_vector
	FROM corpus_passages p
	WHERE p.search_vector @@ ` + anyLexemeQuery + `
)
SELECT p.passage_key, p.reference, p.text,
	d.code AS document_code, d.official_url, v.version,
	ts_rank_cd(m.search_vector, ` + anyLexemeQuery + `) AS rank
FROM matches m
JOIN corpus_passages p ON p.id = m.id
JOIN corpus_documents d ON d.id = m.document_id
JOIN corpus_versions v ON v.id = d.corpus_version_id
WHERE v.status = 'active'
	AND v.fiscal_year = ?
%s
ORDER BY rank DESC, p.passage_key
LIMIT ?`

// anyLexemeQuery is inlined (not a CTE column) so the planner folds it at plan
// time, estimates its selectivity and can use the GIN index.
const anyLexemeQuery = `replace(plainto_tsquery('spanish', ?::text)::text, ' & ', ' | ')::tsquery`

// Repository searches PostgreSQL's stored Spanish tsvector. maximumResults
// is a deployment setting bounded by the legal corpus candidate cap.
type Repository struct {
	maximumResults int
}

var _ domain.PassageSearch = Repository{}

// NewRepository creates a repository with a configured result cap of 1–8.
func NewRepository(maximumResults int) (Repository, error) {
	if maximumResults < 1 || maximumResults > domain.MaxSearchResults {
		return Repository{}, domain.ErrInvalidLimit
	}
	return Repository{maximumResults: maximumResults}, nil
}

// Search returns passages only from the active version for the requested year.
func (r Repository) Search(ctx context.Context, query string, filter domain.SearchFilter, limit int) ([]domain.Passage, error) {
	if filter.FiscalYear < domain.MinFiscalYear || filter.FiscalYear > domain.MaxFiscalYear {
		return nil, domain.ErrInvalidYear
	}
	if limit < 1 || limit > r.maximumResults {
		return nil, domain.ErrInvalidLimit
	}
	normalized := domain.NormalizeText(query)
	if normalized == "" {
		return []domain.Passage{}, nil
	}

	db, err := pgdb.Conn(ctx)
	if err != nil {
		return nil, err
	}
	querySQL, args := buildSearchQuery(normalized, filter, limit)
	var rows []searchRow
	if err := db.Raw(querySQL, args...).Scan(&rows).Error; err != nil {
		return nil, fmt.Errorf("legalcorpus search: query passages: %w", err)
	}
	passages := make([]domain.Passage, 0, len(rows))
	for _, row := range rows {
		passages = append(passages, domain.Passage{
			PassageKey: row.PassageKey, Reference: row.Reference, Text: row.Text,
			DocumentCode: row.DocumentCode, OfficialURL: row.OfficialURL, Version: row.Version,
		})
	}
	return passages, nil
}

type searchRow struct {
	PassageKey   string  `gorm:"column:passage_key"`
	Reference    string  `gorm:"column:reference"`
	Text         string  `gorm:"column:text"`
	DocumentCode string  `gorm:"column:document_code"`
	OfficialURL  string  `gorm:"column:official_url"`
	Version      string  `gorm:"column:version"`
	Rank         float64 `gorm:"column:rank"`
}

func buildSearchQuery(normalized string, filter domain.SearchFilter, limit int) (string, []any) {
	var documentFilter string
	args := []any{normalized, normalized, filter.FiscalYear}
	if len(filter.DocumentCodes) > 0 {
		placeholders := make([]string, len(filter.DocumentCodes))
		for i, code := range filter.DocumentCodes {
			placeholders[i] = "?"
			args = append(args, code)
		}
		documentFilter = "\n\tAND d.code IN (" + strings.Join(placeholders, ", ") + ")"
	}
	args = append(args, limit)
	return fmt.Sprintf(searchStatement, documentFilter), args
}
