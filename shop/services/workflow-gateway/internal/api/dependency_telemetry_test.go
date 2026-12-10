package api_test

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"testing"

	"github.com/prometheus/client_golang/prometheus"

	"octo-drone-shop/services/workflow-gateway/internal/api"
	"octo-drone-shop/services/workflow-gateway/internal/config"
	"octo-drone-shop/services/workflow-gateway/internal/telemetry"
	"octo-drone-shop/services/workflow-gateway/internal/workflows"
)

func TestModuleDependencyBaselineAndOTelAlignment(t *testing.T) {
	requires := readGoModRequires(t, filepath.Join("..", "..", "go.mod"))

	minimums := map[string]string{
		"github.com/prometheus/client_golang":                              "v1.24.1",
		"go.opentelemetry.io/contrib/instrumentation/net/http/otelhttp":    "v0.70.0",
		"go.opentelemetry.io/otel":                                         "v1.45.0",
		"go.opentelemetry.io/otel/exporters/otlp/otlptrace/otlptracehttp": "v1.45.0",
		"go.opentelemetry.io/otel/sdk":                                     "v1.45.0",
		"go.opentelemetry.io/otel/trace":                                   "v1.45.0",
		"google.golang.org/grpc":                                           "v1.83.1",
	}

	for modulePath, minVersion := range minimums {
		got, ok := requires[modulePath]
		if !ok {
			t.Errorf("missing required module %s (want >= %s)", modulePath, minVersion)
			continue
		}
		if !semverAtLeast(t, got, minVersion) {
			t.Errorf("module %s version %s is below %s", modulePath, got, minVersion)
		}
	}

	otelRootVersion := requires["go.opentelemetry.io/otel"]
	for modulePath, version := range requires {
		if modulePath == "go.opentelemetry.io/otel" || strings.HasPrefix(modulePath, "go.opentelemetry.io/otel/") {
			if version != otelRootVersion {
				t.Errorf("OpenTelemetry module skew: %s is %s while go.opentelemetry.io/otel is %s", modulePath, version, otelRootVersion)
			}
		}
	}
}

func TestRouterCatalogMetricsAndOTLPTraceExport(t *testing.T) {
	reg := prometheus.NewRegistry()
	prevReg, prevGather := prometheus.DefaultRegisterer, prometheus.DefaultGatherer
	prometheus.DefaultRegisterer = reg
	prometheus.DefaultGatherer = reg
	t.Cleanup(func() {
		prometheus.DefaultRegisterer = prevReg
		prometheus.DefaultGatherer = prevGather
	})

	var (
		mu          sync.Mutex
		exportPosts int
		authHeader  string
		bodyBytes   int
	)
	collector := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || r.URL.Path != "/20200101/opentelemetry/private/v1/traces" {
			http.NotFound(w, r)
			return
		}
		payload, _ := io.ReadAll(r.Body)
		mu.Lock()
		exportPosts++
		authHeader = r.Header.Get("Authorization")
		bodyBytes += len(payload)
		mu.Unlock()
		w.WriteHeader(http.StatusOK)
	}))
	defer collector.Close()

	ctx := context.Background()
	tel, err := telemetry.New(ctx, telemetry.Config{
		ServiceName:       "workflow-gateway-test",
		AppName:           "octo-workflow-gateway",
		Environment:       "test",
		APMEndpoint:       collector.URL,
		APMPrivateDataKey: "placeholder",
	})
	if err != nil {
		t.Fatalf("telemetry.New: %v", err)
	}

	cfg := config.Config{
		AppName:        "octo-workflow-gateway",
		ServiceName:    "workflow-gateway-test",
		Environment:    "test",
		AllowedOrigins: []string{"http://localhost:8080"},
	}
	svc := workflows.New(cfg, nil, tel)
	handler := api.New(cfg, svc, tel).Handler()

	const requests = 4
	var wg sync.WaitGroup
	wg.Add(requests)
	for i := 0; i < requests; i++ {
		go func() {
			defer wg.Done()
			req := httptest.NewRequest(http.MethodGet, "/api/workflows/catalog", nil)
			req.Header.Set("Origin", "http://localhost:8080")
			rec := httptest.NewRecorder()
			handler.ServeHTTP(rec, req)
			if rec.Code != http.StatusOK {
				t.Errorf("catalog status = %d, want 200", rec.Code)
				return
			}
			var body struct {
				Queries []workflows.QuerySpec `json:"queries"`
			}
			if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
				t.Errorf("decode catalog response: %v", err)
				return
			}
			if len(body.Queries) == 0 {
				t.Errorf("expected non-empty workflow catalog")
			}
		}()
	}
	wg.Wait()

	metricsReq := httptest.NewRequest(http.MethodGet, "/metrics", nil)
	metricsRec := httptest.NewRecorder()
	handler.ServeHTTP(metricsRec, metricsReq)
	if metricsRec.Code != http.StatusOK {
		t.Fatalf("metrics status = %d, want 200", metricsRec.Code)
	}
	metricsBody := metricsRec.Body.String()
	wantCounter := `workflow_gateway_http_requests_total{method="GET",route="catalog",status="200"} 4`
	if !strings.Contains(metricsBody, wantCounter) {
		t.Fatalf("metrics output missing %q:\n%s", wantCounter, metricsBody)
	}

	if err := tel.Shutdown(ctx); err != nil {
		t.Fatalf("telemetry.Shutdown: %v", err)
	}

	mu.Lock()
	defer mu.Unlock()
	if exportPosts == 0 || bodyBytes == 0 {
		t.Fatalf("expected OTLP HTTP trace export (posts=%d, bytes=%d)", exportPosts, bodyBytes)
	}
	if authHeader != "dataKey placeholder" {
		t.Fatalf("OTLP Authorization header = %q, want %q", authHeader, "dataKey placeholder")
	}
}

func readGoModRequires(t *testing.T, path string) map[string]string {
	t.Helper()
	raw, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("read %s: %v", path, err)
	}
	requires := make(map[string]string)
	inRequire := false
	for _, line := range strings.Split(string(raw), "\n") {
		fields := strings.Fields(strings.SplitN(line, "//", 2)[0])
		if len(fields) == 0 {
			continue
		}
		switch {
		case len(fields) == 2 && fields[0] == "require" && fields[1] == "(":
			inRequire = true
		case len(fields) == 1 && fields[0] == ")":
			inRequire = false
		case inRequire && len(fields) >= 2:
			requires[fields[0]] = fields[1]
		case fields[0] == "require" && len(fields) >= 3:
			requires[fields[1]] = fields[2]
		}
	}
	return requires
}

func semverAtLeast(t *testing.T, got, want string) bool {
	t.Helper()
	g := parseSemver(t, got)
	w := parseSemver(t, want)
	for i := range g {
		if g[i] != w[i] {
			return g[i] > w[i]
		}
	}
	return true
}

func parseSemver(t *testing.T, v string) [3]int {
	t.Helper()
	trimmed := strings.TrimPrefix(v, "v")
	trimmed = strings.SplitN(trimmed, "-", 2)[0]
	trimmed = strings.SplitN(trimmed, "+", 2)[0]
	parts := strings.Split(trimmed, ".")
	if len(parts) != 3 {
		t.Fatalf("unsupported semver %q", v)
	}
	var out [3]int
	for i, p := range parts {
		n, err := strconv.Atoi(p)
		if err != nil {
			t.Fatalf("invalid semver %q: %v", v, err)
		}
		out[i] = n
	}
	return out
}
