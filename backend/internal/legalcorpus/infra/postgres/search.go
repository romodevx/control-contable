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
	p.content_sha256 AS content_hash, d.code AS document_code, d.official_url, d.dof_date::text AS published_on, v.version,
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
var _ domain.PassageLookup = Repository{}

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
			PassageKey: row.PassageKey, Reference: row.Reference, Text: row.Text, ContentHash: row.ContentHash,
			DocumentCode: row.DocumentCode, OfficialURL: row.OfficialURL, PublishedOn: row.PublishedOn, Version: row.Version,
		})
	}
	return passages, nil
}

// LookupByKey returns a passage only when its owning corpus version is active for the year.
func (r Repository) LookupByKey(ctx context.Context, fiscalYear int, passageKey string) (domain.Passage, bool, error) {
	if fiscalYear < domain.MinFiscalYear || fiscalYear > domain.MaxFiscalYear {
		return domain.Passage{}, false, domain.ErrInvalidYear
	}
	if strings.TrimSpace(passageKey) == "" {
		return domain.Passage{}, false, nil
	}
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return domain.Passage{}, false, err
	}
	var row searchRow
	err = db.Raw(`SELECT p.passage_key, p.reference, p.text, p.content_sha256 AS content_hash,
		d.code AS document_code, d.official_url, d.dof_date::text AS published_on, v.version
		FROM corpus_passages p
		JOIN corpus_documents d ON d.id=p.document_id
		JOIN corpus_versions v ON v.id=d.corpus_version_id
		WHERE v.status='active' AND v.fiscal_year=? AND p.passage_key=?
		ORDER BY p.document_id, p.id
		LIMIT 1`, fiscalYear, passageKey).Scan(&row).Error
	if err != nil {
		return domain.Passage{}, false, fmt.Errorf("legalcorpus lookup: resolve active passage: %w", err)
	}
	if row.PassageKey == "" {
		return domain.Passage{}, false, nil
	}
	return domain.Passage{PassageKey: row.PassageKey, Reference: row.Reference, Text: row.Text,
		ContentHash: row.ContentHash, DocumentCode: row.DocumentCode, OfficialURL: row.OfficialURL,
		PublishedOn: row.PublishedOn, Version: row.Version}, true, nil
}

// ActiveVersion returns the active release identifier for a fiscal year.
func (Repository) ActiveVersion(ctx context.Context, fiscalYear int) (string, bool, error) {
	if fiscalYear < domain.MinFiscalYear || fiscalYear > domain.MaxFiscalYear {
		return "", false, domain.ErrInvalidYear
	}
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return "", false, err
	}
	var row struct {
		Version string `gorm:"column:version"`
	}
	err = db.Raw(`SELECT version FROM corpus_versions WHERE status='active' AND fiscal_year=? LIMIT 1`, fiscalYear).Scan(&row).Error
	if err != nil {
		return "", false, fmt.Errorf("legalcorpus active version: query version: %w", err)
	}
	return row.Version, row.Version != "", nil
}

type searchRow struct {
	PassageKey   string  `gorm:"column:passage_key"`
	Reference    string  `gorm:"column:reference"`
	Text         string  `gorm:"column:text"`
	ContentHash  string  `gorm:"column:content_hash"`
	DocumentCode string  `gorm:"column:document_code"`
	OfficialURL  string  `gorm:"column:official_url"`
	PublishedOn  string  `gorm:"column:published_on"`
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
