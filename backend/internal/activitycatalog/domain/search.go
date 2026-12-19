// Package domain defines the activity catalog search contract.
package domain

import "context"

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
