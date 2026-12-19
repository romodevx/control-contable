//go:build anthropic_live

package anthropicai

import (
	"context"
	"errors"
	"image"
	"image/color"
	"image/png"
	"os"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

func TestAnthropicLiveSmoke(t *testing.T) {
	apiKey := os.Getenv("ANTHROPIC_API_KEY")
	if apiKey == "" {
		t.Skip("ANTHROPIC_API_KEY is unset")
	}
	img := image.NewRGBA(image.Rect(0, 0, 2, 2))
	img.Set(0, 0, color.White)
	var encoded []byte
	buffer := &byteBuffer{data: &encoded}
	require.NoError(t, png.Encode(buffer, img))
	client := New(config.AI{APIKey: config.NewSecret(apiKey), RequestTimeout: 20 * time.Second, MaxRetries: 1})
	_, _, err := client.Read(context.Background(), domain.Document{Kind: domain.DocumentPNG, Bytes: encoded}, "claude-haiku-5-5", nil)
	if err != nil {
		require.False(t, errors.Is(err, domain.ErrUnavailable), "provider should be reachable: %v", err)
	}
}

type byteBuffer struct{ data *[]byte }

func (b *byteBuffer) Write(p []byte) (int, error) {
	*b.data = append(*b.data, p...)
	return len(p), nil
}
