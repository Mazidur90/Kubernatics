package main

import (
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net/http"
	"os"
	"time"
)

var backendURL = getEnv("BACKEND_URL", "http://backend/api")

func getEnv(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}

type BackendResponse struct {
	Version   string `json:"version"`
	Message   string `json:"message"`
	Timestamp string `json:"timestamp"`
}

func indexHandler(w http.ResponseWriter, r *http.Request) {
	// Call backend — Istio handles traffic splitting transparently
	client := &http.Client{Timeout: 5 * time.Second}
	resp, err := client.Get(backendURL)

	var backendData BackendResponse
	var backendStatus string

	if err != nil {
		backendStatus = fmt.Sprintf("ERROR: %v", err)
		backendData = BackendResponse{Version: "unknown", Message: "backend unreachable"}
	} else {
		defer resp.Body.Close()
		body, _ := io.ReadAll(resp.Body)
		json.Unmarshal(body, &backendData)
		backendStatus = fmt.Sprintf("HTTP %d", resp.StatusCode)
	}

	// Color-code by backend version (canary demo)
	color := "#4caf50" // green = stable v1
	if backendData.Version == "v2" {
		color = "#ff9800" // orange = canary v2
	}

	fmt.Fprintf(w, `
<!DOCTYPE html>
<html>
<head>
  <title>Service Mesh Canary Demo</title>
  <meta http-equiv="refresh" content="3">
  <style>
    body { font-family: monospace; background: #0d1117; color: #c9d1d9; padding: 40px; }
    .card { border: 2px solid %s; border-radius: 8px; padding: 24px; max-width: 640px; margin-bottom: 16px; }
    h1 { color: #58a6ff; }
    .version { background: %s; color: #000; padding: 4px 12px; border-radius: 12px; font-weight: bold; }
    .label { color: #8b949e; font-size: 12px; text-transform: uppercase; letter-spacing: 1px; }
    .traffic { display: flex; gap: 12px; margin-top: 12px; }
    .bar { height: 20px; background: #4caf50; border-radius: 4px; display: inline-block; }
    .bar.canary { background: #ff9800; }
  </style>
</head>
<body>
  <h1>Service Mesh — Canary Deployment</h1>
  <div class="card">
    <div class="label">Backend Response</div>
    <p>Version: <span class="version">%s</span></p>
    <p>Message: %s</p>
    <p>HTTP Status: %s</p>
    <p>Backend URL: %s</p>
  </div>
  <div class="card" style="border-color:#30363d">
    <div class="label">Traffic Split (Istio VirtualService)</div>
    <div class="traffic">
      <div>
        <div class="bar" style="width:190px"></div>
        <div>v1 stable — 95%%</div>
      </div>
      <div>
        <div class="bar canary" style="width:10px"></div>
        <div>v2 canary — 5%%</div>
      </div>
    </div>
    <p style="color:#8b949e;font-size:12px;margin-top:8px">
      Page auto-refreshes every 3s. Watch version tag flip to orange ~1 in 20 requests.
    </p>
  </div>
</body>
</html>`, color, color, backendData.Version, backendData.Message, backendStatus, backendURL)
}

func healthHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]string{"status": "healthy", "component": "frontend"})
}

func main() {
	port := getEnv("PORT", "8080")
	mux := http.NewServeMux()
	mux.HandleFunc("/", indexHandler)
	mux.HandleFunc("/health", healthHandler)
	log.Printf("frontend starting on :%s, backend=%s", port, backendURL)
	log.Fatal(http.ListenAndServe(":"+port, mux))
}
