package usecase

import (
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/clock"
)

func TestTodayUsesMexicoCityCalendarDateAcrossMidnight(t *testing.T) {
	for _, tt := range []struct {
		name string
		now  time.Time
		want string
	}{
		{name: "23:30 local", now: time.Date(2026, 12, 12, 23, 30, 0, 0, clock.Location()), want: "2026-12-12"},
		{name: "00:30 local", now: time.Date(2026, 12, 13, 0, 30, 0, 0, clock.Location()), want: "2026-12-13"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			require.Equal(t, tt.want, today(tt.now).String())
		})
	}
}
