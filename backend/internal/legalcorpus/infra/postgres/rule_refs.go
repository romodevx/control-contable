package postgres

import (
	"context"
	"fmt"

	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
)

// RuleRefsRepository reads CPA rule mappings owned by an active corpus release.
type RuleRefsRepository struct{}

// NewRuleRefsRepository creates the stateless active-version mapping reader.
func NewRuleRefsRepository() RuleRefsRepository { return RuleRefsRepository{} }

// Refs returns distinct stable keys for a regime/category and active fiscal year.
func (RuleRefsRepository) Refs(ctx context.Context, category, regime string, fiscalYear int) ([]string, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return nil, err
	}
	var rows []struct {
		PassageKey string `gorm:"column:passage_key"`
	}
	err = db.Raw(`SELECT DISTINCT r.passage_key
		FROM rule_legal_refs r
		JOIN corpus_versions v ON v.id=r.corpus_version_id
		WHERE r.category_code=? AND r.regime_code=? AND v.fiscal_year=? AND v.status='active'
		ORDER BY r.passage_key`, category, regime, fiscalYear).Scan(&rows).Error
	if err != nil {
		return nil, fmt.Errorf("legalcorpus rule refs: query active mappings: %w", err)
	}
	keys := make([]string, 0, len(rows))
	for _, row := range rows {
		keys = append(keys, row.PassageKey)
	}
	return keys, nil
}
