package main

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"

	"github.com/romodevx/control-contable/backend/internal/platform/clock"
)

// The startup corpus probe checks the Mexico City fiscal year, not the UTC one:
// 31 Dec 23:30 in Mexico City is already 1 Jan in UTC (LG epic review, minor 2).
func TestCorpusProbeYear_usesTheMexicoCityFiscalYear(t *testing.T) {
	for _, tc := range []struct {
		name    string
		instant time.Time
		want    int
	}{
		{name: "31 Dec 23:30 Mexico City is 1 Jan UTC", instant: time.Date(2027, time.January, 1, 5, 30, 0, 0, time.UTC), want: 2026},
		{name: "1 Jan 00:00 Mexico City", instant: time.Date(2027, time.January, 1, 6, 0, 0, 0, time.UTC), want: 2027},
	} {
		t.Run(tc.name, func(t *testing.T) {
			assert.Equal(t, tc.want, corpusProbeYear(clock.NewFixed(tc.instant)))
			assert.Equal(t, tc.want, corpusProbeYear(utcClock{tc.instant}), "a clock that is not zoned still reads Mexico City")
		})
	}
}

// utcClock returns its instant in UTC, as a clock that ignored clock.Location would.
type utcClock struct{ instant time.Time }

func (c utcClock) Now() time.Time { return c.instant.UTC() }
