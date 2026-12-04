// Command load is a minimal closed-loop HTTP load generator: c workers, each
// sending the next request as soon as the previous one returns, over keep-alive.
package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"net/http"
	"os"
	"slices"
	"sync"
	"time"
)

type result struct {
	URL         string  `json:"url"`
	Concurrency int     `json:"concurrency"`
	Requests    int     `json:"requests"`
	Errors      int     `json:"errors"`
	RPS         float64 `json:"rps"`
	P50ms       float64 `json:"p50_ms"`
	P90ms       float64 `json:"p90_ms"`
	P99ms       float64 `json:"p99_ms"`
	MaxMs       float64 `json:"max_ms"`
	Sample      string  `json:"sample"`
}

func main() {
	url := flag.String("url", "", "target URL")
	concurrency := flag.Int("c", 1, "concurrent connections")
	duration := flag.Duration("d", 10*time.Second, "measured duration")
	warmup := flag.Duration("w", 2*time.Second, "warmup duration (not measured)")
	flag.Parse()

	client := &http.Client{
		Timeout:   30 * time.Second,
		Transport: &http.Transport{MaxIdleConnsPerHost: *concurrency, MaxConnsPerHost: *concurrency},
	}

	sample, err := fetch(client, *url)
	if err != nil {
		fmt.Fprintln(os.Stderr, "probe failed:", err)
		os.Exit(1)
	}

	run(client, *url, *concurrency, *warmup)
	latencies, errors := run(client, *url, *concurrency, *duration)

	slices.Sort(latencies)
	res := result{
		URL: *url, Concurrency: *concurrency, Requests: len(latencies), Errors: errors,
		RPS:    float64(len(latencies)) / duration.Seconds(),
		P50ms:  percentile(latencies, 0.50),
		P90ms:  percentile(latencies, 0.90),
		P99ms:  percentile(latencies, 0.99),
		MaxMs:  percentile(latencies, 1),
		Sample: sample,
	}
	json.NewEncoder(os.Stdout).Encode(res)
}

func run(client *http.Client, url string, concurrency int, duration time.Duration) ([]time.Duration, int) {
	deadline := time.Now().Add(duration)
	var mu sync.Mutex
	var all []time.Duration
	errors := 0
	var wg sync.WaitGroup

	for range concurrency {
		wg.Go(func() {
			local := make([]time.Duration, 0, 4096)
			localErrors := 0
			for time.Now().Before(deadline) {
				start := time.Now()
				if _, err := fetch(client, url); err != nil {
					localErrors++
					continue
				}
				local = append(local, time.Since(start))
			}
			mu.Lock()
			all = append(all, local...)
			errors += localErrors
			mu.Unlock()
		})
	}
	wg.Wait()

	return all, errors
}

func fetch(client *http.Client, url string) (string, error) {
	resp, err := client.Get(url)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()

	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return "", err
	}
	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("status %d: %.200s", resp.StatusCode, body)
	}

	return string(body), nil
}

func percentile(sorted []time.Duration, p float64) float64 {
	if len(sorted) == 0 {
		return 0
	}
	i := min(int(float64(len(sorted)-1)*p), len(sorted)-1)

	return float64(sorted[i].Microseconds()) / 1000
}
