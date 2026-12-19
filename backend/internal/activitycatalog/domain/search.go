// Package domain defines the activity catalog search contract.
package domain

import (
	"context"
	"errors"
)

// ErrInvalidCursor reports a malformed or mismatched catalog cursor.
var ErrInvalidCursor = errors.New("invalid activity cursor")

// MaxSearchResults bounds result sets returned to a suggestion operation.
const MaxSearchResults = 30

// Activity is one public SAT catalog entry.
type Activity struct {
	Code        string
	Group       string
	Subgroup    string
	Description string
	Includes    string
}

// ActivitySearch is the port used by activity picker and suggestion use cases.
type ActivitySearch interface {
	TopN(ctx context.Context, query string, n int) ([]Activity, error)
}

// ActivityPage is one bounded catalog slice and its opaque continuation token.
type ActivityPage struct {
	Items      []Activity
	NextCursor string
}

// PaginatedActivitySearch is the cursor-paginated picker query.
type PaginatedActivitySearch interface {
	SearchPage(ctx context.Context, query, cursor string, limit int) (ActivityPage, error)
}
