package main

import (
	"os"
	"os/exec"
	"regexp"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
)

func env(values map[string]string) func(string) string {
	return func(key string) string { return values[key] }
}

func TestRequiresDevelopmentEnvironment(t *testing.T) {
	require.NoError(t, requireDev(env(map[string]string{"APP_ENV": "dev"})))
	for _, appEnv := range []string{"", "staging", "production", "DEV"} {
		t.Run(appEnv, func(t *testing.T) { require.Error(t, requireDev(env(map[string]string{"APP_ENV": appEnv}))) })
	}
}

func TestRefusesManagedRuntimeEvenWithDevEnvironment(t *testing.T) {
	for _, key := range []string{"K_SERVICE", "CLOUD_RUN_JOB"} {
		t.Run(key, func(t *testing.T) {
			require.Error(t, requireDev(env(map[string]string{"APP_ENV": "dev", key: "anything"})))
		})
	}
}

// TestImageDoesNotBakeTheDevEnvironment: requireDev must read APP_ENV from the
// runtime environment (compose sets it), never from the image, or the image would
// pass its own guard wherever it runs (security review R4).
func TestImageDoesNotBakeTheDevEnvironment(t *testing.T) {
	dockerfile, err := os.ReadFile("../../Dockerfile.rcfake")
	require.NoError(t, err)
	require.NotRegexp(t, regexp.MustCompile(`(?mi)^\s*(ENV|ARG)\b.*\bAPP_ENV\b`), string(dockerfile))

	compose, err := os.ReadFile("../../../infra/local/compose.yaml")
	require.NoError(t, err)
	_, service, found := strings.Cut(string(compose), "\n  rcfake:\n")
	require.True(t, found, "compose must define the rcfake service")
	require.Regexp(t, regexp.MustCompile(`(?m)^\s+APP_ENV: dev$`), service, "compose must supply APP_ENV=dev at run time")
}

// TestProductionBinariesDoNotLinkTheFake: a linked package does not show up in the
// image file list, so the production commands' dependency graphs are checked too.
func TestProductionBinariesDoNotLinkTheFake(t *testing.T) {
	if testing.Short() {
		t.Skip("runs go list")
	}
	out, err := exec.Command("go", "list", "-deps", "../api", "../worker", "../migrate").CombinedOutput()
	require.NoError(t, err, string(out))
	require.NotEmpty(t, out)
	for _, pkg := range strings.Fields(string(out)) {
		require.NotContains(t, pkg, "rcfake", "production binaries must not link the RevenueCat fake")
	}
}
