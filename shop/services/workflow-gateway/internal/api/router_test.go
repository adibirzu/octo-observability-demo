package api

import (
	"context"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"octo-drone-shop/services/workflow-gateway/internal/config"
	"octo-drone-shop/services/workflow-gateway/internal/database"
	"octo-drone-shop/services/workflow-gateway/internal/telemetry"
	"octo-drone-shop/services/workflow-gateway/internal/workflows"
)

func TestReadinessAndErrorsDoNotExposeDatabaseDetails(t *testing.T) {
	dir := t.TempDir()
	wallet := "testalias = (DESCRIPTION=(ADDRESS=(HOST=synthetic)(PORT=1234))(CONNECT_DATA=(SERVICE_NAME=synthetic)))"
	if err := os.WriteFile(filepath.Join(dir, "tnsnames.ora"), []byte(wallet), 0600); err != nil {
		t.Fatal(err)
	}
	cfg := config.Config{OracleWalletDir: dir, OracleDSN: "testalias"}
	store, err := database.New(cfg)
	if err != nil {
		t.Fatal(err)
	}
	if err := store.Close(); err != nil {
		t.Fatal(err)
	}
	tel, err := telemetry.New(context.Background(), telemetry.Config{})
	if err != nil {
		t.Fatal(err)
	}
	defer tel.Shutdown(context.Background())
	handler := New(cfg, workflows.New(cfg, store, tel), tel).Handler()
	for _, tc := range []struct {
		path   string
		status int
	}{
		{"/health", http.StatusOK},
		{"/ready", http.StatusServiceUnavailable},
		{"/api/workflows/overview", http.StatusInternalServerError},
		{"/api/components/snapshots", http.StatusInternalServerError},
		{"/api/query-lab/executions", http.StatusInternalServerError},
	} {
		response := httptest.NewRecorder()
		handler.ServeHTTP(response, httptest.NewRequest(http.MethodGet, tc.path, nil))
		if response.Code != tc.status || strings.Contains(response.Body.String(), "database is closed") {
			t.Errorf("%s: %d %s", tc.path, response.Code, response.Body.String())
		}
	}
}

func TestStoredErrorsAreRedacted(t *testing.T) {
	rows := []map[string]any{{"error_message": "sensitive-marker", "status": "error"}}
	redactExecutionErrors(rows)
	if rows[0]["error_message"] == "sensitive-marker" {
		t.Fatal("stored error exposed")
	}
}
