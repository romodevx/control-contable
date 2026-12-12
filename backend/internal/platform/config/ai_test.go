package config_test

import (
	"context"
	"fmt"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

func TestLoadAI(t *testing.T) {
	tests := []struct {
		name    string
		env     map[string]string
		want    config.AI
		wantErr string
	}{
		{name: "defaults", env: map[string]string{}, want: config.AI{ExtractModel: "claude-haiku-5-5", EscalationModel: "claude-sonnet-5-5", RequestTimeout: 20 * time.Second, MaxRetries: 1}},
		{name: "overrides", env: map[string]string{"ANTHROPIC_API_KEY": "runtime-secret-value", "AI_EXTRACT_MODEL": "custom", "AI_ESCALATION_MODEL": "other", "AI_REQUEST_TIMEOUT": "9s", "AI_MAX_RETRIES": "3"}, want: config.AI{APIKey: config.NewSecret("runtime-secret-value"), ExtractModel: "custom", EscalationModel: "other", RequestTimeout: 9 * time.Second, MaxRetries: 3}},
		{name: "bad timeout", env: map[string]string{"AI_REQUEST_TIMEOUT": "soon"}, wantErr: "AI_REQUEST_TIMEOUT"},
		{name: "bad retries", env: map[string]string{"AI_MAX_RETRIES": "-1"}, wantErr: "AI_MAX_RETRIES"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			lookup := lookupFrom(tt.env)
			got, err := config.LoadAI(context.Background(), lookup, config.NewEnvSecrets(lookup))
			if tt.wantErr != "" {
				require.ErrorContains(t, err, tt.wantErr)
				return
			}
			require.NoError(t, err)
			require.Equal(t, tt.want, got)
			if got.APIKey.Reveal() != "" {
				require.NotContains(t, fmt.Sprintf("%+v", got), got.APIKey.Reveal())
				require.NotContains(t, got.APIKey.String(), got.APIKey.Reveal())
			}
		})
	}
}
