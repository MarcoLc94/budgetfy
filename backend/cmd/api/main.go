// Comando api: servidor HTTP de Budgetfy.
package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/budgetfy/backend/internal/api"
	"github.com/budgetfy/backend/internal/auth"
	"github.com/budgetfy/backend/internal/config"
	"github.com/budgetfy/backend/internal/db"
	"github.com/budgetfy/backend/internal/hub"
	"github.com/budgetfy/backend/internal/store"
)

func main() {
	log := slog.New(slog.NewJSONHandler(os.Stdout, nil))
	if err := run(log); err != nil {
		log.Error("fallo", "err", err)
		os.Exit(1)
	}
}

func run(log *slog.Logger) error {
	cfg, err := config.Load()
	if err != nil {
		return err
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	pool, err := db.Open(ctx, cfg.DatabaseURL)
	if err != nil {
		return err
	}
	defer pool.Close()
	if err := db.Migrate(ctx, pool); err != nil {
		return err
	}

	srv := &api.Server{
		Store:      store.Store{DB: pool},
		Google:     auth.NewGoogleVerifier(cfg.GoogleClientIDs),
		Tokens:     auth.Tokens{Secret: cfg.JWTSecret, TTL: cfg.AccessTTL},
		RefreshTTL: cfg.RefreshTTL,
		Hub:        hub.New(),
		Log:        log,
	}
	httpSrv := &http.Server{
		Addr:              cfg.Addr,
		Handler:           srv.Routes(),
		ReadHeaderTimeout: 10 * time.Second,
	}
	go func() {
		<-ctx.Done()
		shutdown, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		httpSrv.Shutdown(shutdown)
	}()
	log.Info("escuchando", "addr", cfg.Addr)
	if err := httpSrv.ListenAndServe(); !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	return nil
}
