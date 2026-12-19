package main

import (
	"testing"

	"github.com/stretchr/testify/require"
)

func TestRequiresDevelopmentEnvironment(t *testing.T) {
	require.NoError(t, requireDev("dev"))
	for _, env := range []string{"", "staging", "production"} {
		t.Run(env, func(t *testing.T) { require.Error(t, requireDev(env)) })
	}
}
