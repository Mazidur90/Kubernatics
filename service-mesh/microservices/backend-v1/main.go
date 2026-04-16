package main

import (
	"encoding/json"
	"log"
	"net/http"
	"os"
	"time"
)

// Backend v1 — stable release
// Simulates a well-behaved service: low latency, zero errors

func healthHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]string{"status": "healthy", "version": "v1"})
}

func apiHandler(w http.ResponseWriter, r *http.Request) {
	// Stable: consistent ~10ms response
	time.Sleep(10 * time.Millisecond)

	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("X-Backend-Version", "v1")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"version":   "v1",
		"message":   "Hello from stable backend v1",
		"timestamp": time.Now().UTC(),
		"host":      mustHostname(),
		"latency":   "~10ms",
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
	log.Printf("backend v1 starting on :%s", port)
	log.Fatal(http.ListenAndServe(":"+port, mux))
}
