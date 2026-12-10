package workflows_test

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"octo-drone-shop/services/workflow-gateway/internal/config"
	"octo-drone-shop/services/workflow-gateway/internal/database"
	"octo-drone-shop/services/workflow-gateway/internal/telemetry"
	"octo-drone-shop/services/workflow-gateway/internal/workflows"
)

func TestServicePreservesFormatSpecifiersInDatabaseErrors(t *testing.T) {
	walletDir := filepath.Join(t.TempDir(), "%s-wallet")
	if err := os.MkdirAll(walletDir, 0o700); err != nil {
		t.Fatalf("mkdir wallet: %v", err)
	}
	tns := "testdb = (DESCRIPTION = (ADDRESS = (PROTOCOL = TCPS)(HOST = localhost)(PORT = 1))(CONNECT_DATA = (SERVICE_NAME = testsvc)))\n"
	if err := os.WriteFile(filepath.Join(walletDir, "tnsnames.ora"), []byte(tns), 0o600); err != nil {
		t.Fatalf("write tnsnames.ora: %v", err)
	}

	cfg := config.Config{
		AppName:             "octo-workflow-gateway",
		ServiceName:         "workflow-gateway-test",
		Environment:         "test",
		OracleDSN:           "testdb",
		OracleUser:          "ADMIN",
		OraclePassword:      "placeholder",
		OracleWalletDir:     walletDir,
		SelectAIProfileName: "OCTO_PROFILE",
	}

	store, err := database.New(cfg)
	if err != nil {
		t.Fatalf("database.New: %v", err)
	}
	t.Cleanup(func() {
		_ = store.Close()
	})

	ctx := context.Background()
	tel, err := telemetry.New(ctx, telemetry.Config{
		ServiceName: cfg.ServiceName,
		AppName:     cfg.AppName,
		Environment: cfg.Environment,
	})
	if err != nil {
		t.Fatalf("telemetry.New: %v", err)
	}
	t.Cleanup(func() {
		_ = tel.Shutdown(ctx)
	})

	svc := workflows.New(cfg, store, tel)

	queryRes, queryErr := svc.RunQuery(ctx, "orders_backlog", "manual")
	if queryErr == nil {
		t.Fatalf("expected RunQuery error when wallet files are missing")
	}
	if !strings.Contains(queryRes.ErrorMessage, "%s-wallet") {
		t.Fatalf("expected query ErrorMessage to contain literal %%s-wallet, got %q", queryRes.ErrorMessage)
	}
	if queryErr.Error() != queryRes.ErrorMessage {
		t.Errorf("RunQuery mangled error message: got %q, want %q", queryErr.Error(), queryRes.ErrorMessage)
	}

	aiRes, aiErr := svc.RunSelectAI(ctx, "top orders", "showsql")
	if aiErr == nil {
		t.Fatalf("expected RunSelectAI error when wallet files are missing")
	}
	if !strings.Contains(aiRes.ErrorMessage, "%s-wallet") {
		t.Fatalf("expected SelectAI ErrorMessage to contain literal %%s-wallet, got %q", aiRes.ErrorMessage)
	}
	if aiErr.Error() != aiRes.ErrorMessage {
		t.Errorf("RunSelectAI mangled error message: got %q, want %q", aiErr.Error(), aiRes.ErrorMessage)
	}
}
