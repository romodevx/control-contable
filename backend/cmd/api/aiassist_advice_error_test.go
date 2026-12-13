package main

import (
	"errors"
	"testing"

	"github.com/stretchr/testify/require"

	aiassistusecase "github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
)

func TestAdviceFactsErrorMarksOnlyUnknownCategory(t *testing.T) {
	fieldErr := func(field, code string) error {
		return apperr.New(apperr.CodeValidationFailed, "One or more fields are invalid.").
			WithFields(apperr.FieldError{Field: field, Code: code, Message: "x"})
	}
	unknown := fieldErr("category_code", "unknown_category")
	marked := adviceFactsError(unknown)
	require.ErrorIs(t, marked, aiassistusecase.ErrAdviceCategoryUnknown)
	require.ErrorIs(t, marked, unknown)

	for name, err := range map[string]error{
		"other field": fieldErr("paid_on", "out_of_range"),
		"other code":  fieldErr("category_code", "required"),
		"plain error": errors.New("boom"),
	} {
		t.Run(name, func(t *testing.T) {
			require.NotErrorIs(t, adviceFactsError(err), aiassistusecase.ErrAdviceCategoryUnknown)
			require.Equal(t, err, adviceFactsError(err))
		})
	}
}
