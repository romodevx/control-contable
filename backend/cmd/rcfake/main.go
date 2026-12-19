// Package main runs the development-only RevenueCat fake server.
package main

import (
	"errors"
	"log/slog"
	"net/http"
	"os"
	"time"

	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/rcfake"
)

func main() {
	if err := requireDev(os.Getenv); err != nil {
		slog.Error("rcfake refused to start", "error", err)
		os.Exit(1)
	}
	addr := os.Getenv("RCFAKE_ADDR")
	if addr == "" {
		addr = ":8081"
	}
	project := os.Getenv("RCFAKE_PROJECT_ID")
	if project == "" {
		project = rcfake.DefaultProjectID
	}
	slog.Info("starting development RevenueCat fake", "addr", addr)
	server := &http.Server{
		Addr: addr, Handler: rcfake.NewForProject(project), ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout: 10 * time.Second, WriteTimeout: 10 * time.Second, IdleTimeout: 60 * time.Second,
	}
	if err := server.ListenAndServe(); err != nil {
		slog.Error("rcfake stopped", "error", err)
		os.Exit(1)
	}
}

// requireDev refuses to start unless the runtime environment (never the image)
// says APP_ENV=dev, and always on Cloud Run (K_SERVICE, CLOUD_RUN_JOB).
func requireDev(getenv func(string) string) error {
	if getenv("APP_ENV") != "dev" {
		return errors.New("cmd/rcfake is permitted only when APP_ENV=dev")
	}
	if getenv("K_SERVICE") != "" || getenv("CLOUD_RUN_JOB") != "" {
		return errors.New("cmd/rcfake must never run on Cloud Run")
	}
	return nil
}
