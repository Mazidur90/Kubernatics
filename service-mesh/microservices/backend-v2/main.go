package main

import (
	"encoding/json"
	"fmt"
	"log"
	"math/rand"
	"net/http"
	"os"
	"time"
)

// Backend v2 — canary release
// Simulates a NEW version being tested:
//   - Slightly higher latency (new feature computation)
//   - Configurable error rate (inject failures for rollback demo)

var (
	// ERROR_RATE: set to "0.3" to inject 30% errors and trigger auto-rollback
	errorRate = getFloatEnv("ERROR_RATE", 0.0)
	// LATENCY_MS: simulate feature overhead
	latencyMS = getIntEnv("LATENCY_MS", 50)
)

func getFloatEnv(key string, def float64) float64 {
	if v := os.Getenv(key); v != "" {
		var f float64
		if n, _ := fmt.Sscanf(v, "%f", &f); n == 1 {
			return f
		}
	}
	return def
}

func getIntEnv(key string, def int) int {
	if v := os.Getenv(key); v != "" {
		var i int
		if n, _ := fmt.Sscanf(v, "%d", &i); n == 1 {
			return i
		}
	}
	return def
}

func healthHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]string{"status": "healthy", "version": "v2"})
}

func apiHandler(w http.ResponseWriter, r *http.Request) {
	// Simulate latency of new feature
	time.Sleep(time.Duration(latencyMS) * time.Millisecond)

	// Inject errors for rollback demo — set ERROR_RATE=0.3 to trigger rollback
	if errorRate > 0 && rand.Float64() < errorRate {
		http.Error(w, `{"error":"internal server error","version":"v2"}`, http.StatusInternalServerError)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("X-Backend-Version", "v2")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"version":    "v2",
		"message":    "Hello from CANARY backend v2 — new feature active!",
		"timestamp":  time.Now().UTC(),
		"host":       mustHostname(),
		"latency":    fmt.Sprintf("~%dms", latencyMS),
		"error_rate": errorRate,
		"new_feature": map[string]interface{}{
			"enabled": true,
			"name":    "enhanced-recommendations",
		},
	})
}

func mustHostname() string {
	h, _ := os.Hostname()
	return h
}

func main() {
	port := "8080"
	if p := os.Getenv("PORT"); p != "" {
		port = p
	}
	mux := http.NewServeMux()
	mux.HandleFunc("/api", apiHandler)
	mux.HandleFunc("/health", healthHandler)
	log.Printf("backend v2 (canary) starting on :%s, error_rate=%.0f%%, latency=%dms",
		port, errorRate*100, latencyMS)
	log.Fatal(http.ListenAndServe(":"+port, mux))
}
