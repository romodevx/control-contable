package usecase

import (
	"context"
	"errors"
	"fmt"
	"strings"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/tx"
)

var errMissingConsentDependency = errors.New("aiassist: missing consent dependency")

// ConsentService validates and records acceptance of the configured AI notice.
type ConsentService struct {
	txm     tx.Manager
	store   ConsentStore
	current domain.ConsentVersion
	clock   clock.Clock
}

// NewConsentService constructs a consent service for one current notice version.
func NewConsentService(txm tx.Manager, store ConsentStore, current string, serviceClock clock.Clock) (*ConsentService, error) {
	if txm == nil || store == nil || serviceClock == nil || len(current) < 1 || len(current) > 32 || strings.TrimSpace(current) != current {
		return nil, errMissingConsentDependency
	}
	return &ConsentService{txm: txm, store: store, current: domain.ConsentVersion(current), clock: serviceClock}, nil
}

// Withdraw marks every active AI consent row for the user as withdrawn.
func (s *ConsentService) Withdraw(ctx context.Context, userID string) error {
	if err := s.txm.ReadWrite(ctx, userID, func(ctx context.Context) error {
		return s.store.Withdraw(ctx, userID, s.clock.Now())
	}); err != nil {
		return fmt.Errorf("aiassist: withdraw consent: %w", err)
	}
	return nil
}

// Accept records consent for the current version. Repeating acceptance is safe.
func (s *ConsentService) Accept(ctx context.Context, userID, version string) error {
	if version != string(s.current) {
		return apperr.New(apperr.CodeValidationFailed, "One or more fields are invalid.").WithFields(apperr.FieldError{
			Field: "version", Code: "consent_version_stale", Message: "Accept the current AI notice version.",
		})
	}
	if err := s.txm.ReadWrite(ctx, userID, func(ctx context.Context) error {
		return s.store.Accept(ctx, userID, s.current)
	}); err != nil {
		return fmt.Errorf("aiassist: accept consent: %w", err)
	}
	return nil
}

// ConsentState reads the active notice version inside the caller's transaction.
func (s *ConsentService) ConsentState(ctx context.Context, userID string) (string, bool, error) {
	accepted, err := s.store.HasAccepted(ctx, userID, s.current)
	if err != nil {
		return "", false, fmt.Errorf("aiassist: read consent: %w", err)
	}
	return string(s.current), accepted, nil
}
