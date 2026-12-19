package usecase

import "context"

// ActivityPageSearch pages the active SAT economic-activity catalog. It
// reads through the transaction in ctx.
type ActivityPageSearch interface {
	SearchPage(ctx context.Context, query, cursor string, limit int) (EconomicActivityCatalogPage, error)
}

// ActivityCatalog lists the economic-activity catalog (listEconomicActivities).
// Global, read-only reference data: no access check, like Catalog.
type ActivityCatalog struct {
	service
	pages ActivityPageSearch
}

// NewActivityCatalog returns the use case over deps (Tx is used) and pages.
func NewActivityCatalog(deps Deps, pages ActivityPageSearch) *ActivityCatalog {
	return &ActivityCatalog{service: newService(deps), pages: pages}
}

// List returns one page of the active catalog, inside a READ ONLY
// transaction as userID. ErrInvalidActivityCursor is returned unchanged.
func (c *ActivityCatalog) List(ctx context.Context, userID, query, cursor string, limit int) (EconomicActivityCatalogPage, error) {
	var page EconomicActivityCatalogPage
	err := c.deps.Tx.ReadOnly(ctx, userID, func(ctx context.Context) error {
		var err error
		page, err = c.pages.SearchPage(ctx, query, cursor, limit)
		return err
	})
	return page, err
}
