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
	if err := requireDev(os.Getenv("APP_ENV")); err != nil {
		slog.Error("rcfake refused to start", "error", err)
		os.Exit(1)
	}
	addr := os.Getenv("RCFAKE_ADDR")
	if addr == "" {
		addr = ":8081"
	}
	slog.Info("starting development RevenueCat fake", "addr", addr)
	server := &http.Server{
		Addr: addr, Handler: rcfake.New(), ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout: 10 * time.Second, WriteTimeout: 10 * time.Second, IdleTimeout: 60 * time.Second,
	}
	if err := server.ListenAndServe(); err != nil {
		slog.Error("rcfake stopped", "error", err)
		os.Exit(1)
	}
}

func requireDev(appEnv string) error {
	if appEnv != "dev" {
		return errors.New("cmd/rcfake is permitted only when APP_ENV=dev")
	}
	return nil
}
