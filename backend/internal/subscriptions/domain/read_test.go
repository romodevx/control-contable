package domain

import (
	"errors"
	"fmt"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
)

func TestBudgetSpentErrorIsTheSentinelAndKeepsTheWait(t *testing.T) {
	err := fmt.Errorf("pull: %w", &BudgetSpentError{RetryAfter: 2 * time.Second})

	assert.ErrorIs(t, err, ErrReadBudgetSpent)
	var spent *BudgetSpentError
	assert.True(t, errors.As(err, &spent))
	assert.Equal(t, 2*time.Second, spent.RetryAfter)
	assert.Contains(t, err.Error(), "retry after 2s")
	assert.NotErrorIs(t, errors.New("other"), ErrReadBudgetSpent)
}
