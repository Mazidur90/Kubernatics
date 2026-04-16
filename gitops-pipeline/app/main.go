package main

import (
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"os"
	"time"
)

var (
	version   = getEnv("APP_VERSION", "v1.0.0")
	buildTime = getEnv("BUILD_TIME", "unknown")
	gitSHA    = getEnv("GIT_SHA", "unknown")
)

type HealthResponse struct {
	Status    string    `json:"status"`
	Version   string    `json:"version"`
	BuildTime string    `json:"build_time"`
	GitSHA    string    `json:"git_sha"`
	Timestamp time.Time `json:"timestamp"`
}

type InfoResponse struct {
	App       string `json:"app"`
	Version   string `json:"version"`
	Env       string `json:"env"`
	GitSHA    string `json:"git_sha"`
	BuildTime string `json:"build_time"`
}

func getEnv(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}

func healthHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	json.NewEncoder(w).Encode(HealthResponse{
		Status:    "healthy",
		Version:   version,
		BuildTime: buildTime,
		GitSHA:    gitSHA,
		Timestamp: time.Now().UTC(),
	})
}

func infoHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(InfoResponse{
		App:       "zero-touch-k8s",
		Version:   version,
		Env:       getEnv("APP_ENV", "production"),
		GitSHA:    gitSHA,
		BuildTime: buildTime,
	})
}

func rootHandler(w http.ResponseWriter, r *http.Request) {
	fmt.Fprintf(w, `
<!DOCTYPE html>
<html>
<head><title>Zero-Touch K8s - GitOps Demo</title>
<style>
  body { font-family: monospace; background: #0d1117; color: #c9d1d9; padding: 40px; }
  .card { border: 1px solid #30363d; border-radius: 8px; padding: 24px; max-width: 600px; }
  h1 { color: #58a6ff; } .tag { background: #1f6feb; padding: 2px 8px; border-radius: 12px; font-size: 12px; }
  .meta { color: #8b949e; font-size: 14px; margin-top: 16px; }
</style>
</head>
<body>
<div class="card">
  <h1>Zero-Touch K8s <span class="tag">GitOps</span></h1>
  <p>Deployment managed by <strong>ArgoCD</strong>. No manual kubectl apply.</p>
  <div class="meta">
    <div>Version: <strong>%s</strong></div>
    <div>Git SHA: <strong>%s</strong></div>
    <div>Built:   <strong>%s</strong></div>
    <div>Env:     <strong>%s</strong></div>
  </div>
  <p style="margin-top:20px;color:#3fb950">&#x2713; Cluster state synced from Git</p>
</div>
</body>
</html>`, version, gitSHA, buildTime, getEnv("APP_ENV", "production"))
}

func main() {
	port := getEnv("PORT", "8080")

	mux := http.NewServeMux()
	mux.HandleFunc("/", rootHandler)
	mux.HandleFunc("/health", healthHandler)
	mux.HandleFunc("/info", infoHandler)

	log.Printf("zero-touch-k8s %s starting on :%s", version, port)
	if err := http.ListenAndServe(":"+port, mux); err != nil {
		log.Fatalf("server failed: %v", err)
	}
}
