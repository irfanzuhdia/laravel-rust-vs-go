#!/usr/bin/env bash
# Snapshots the machine, toolchains and app configuration a benchmark run used,
# so results can be compared (or distrusted) later. Writes bench/results/environment.md.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/bench/results/environment.md"
mkdir -p "$(dirname "$OUT")"

hw() { system_profiler SPHardwareDataType 2>/dev/null | sed -n "s/^ *$1: //p"; }

{
  echo "# Test environment"
  echo
  echo "Captured: $(date -u +%Y-%m-%dT%H:%M:%SZ) (phase: ${1:-unspecified})"
  echo
  echo "## Machine"
  echo
  echo "| Item | Value |"
  echo "| --- | --- |"
  echo "| Model | $(hw 'Model Name') ($(hw 'Model Identifier')) |"
  echo "| Chip | $(hw 'Chip') |"
  echo "| Cores | $(hw 'Total Number of Cores') |"
  echo "| Memory | $(hw 'Memory') |"
  echo "| OS | macOS $(sw_vers -productVersion) ($(sw_vers -buildVersion)), $(uname -m) |"
  echo "| Power source | $(pmset -g batt | head -1 | sed "s/Now drawing from //; s/'//g") — $(pmset -g batt | sed -n 2p | awk -F'\t' '{print $2}' | cut -d';' -f1-2) |"
  echo "| Low Power Mode | $(pmset -g | awk '/lowpowermode/{print ($2=="1")?"on":"off"}') |"
  echo "| Thermal warnings | $(pmset -g therm 2>/dev/null | grep -q 'No thermal warning' && echo none recorded || pmset -g therm | tr '\n' ' ') |"
  echo "| Load average at capture | $(sysctl -n vm.loadavg | tr -d '{}') |"
  echo
  echo "## Toolchains"
  echo
  echo "| Item | Value |"
  echo "| --- | --- |"
  echo "| Rust | $(cd "$ROOT/laravel-rust" && rustc --version) (pinned by rust-toolchain.toml) |"
  echo "| Cargo | $(cd "$ROOT/laravel-rust" && cargo --version) |"
  echo "| Go | $(cd "$ROOT/laravel-go" && go version) (pinned by go.mod toolchain line) |"
  echo "| laravel-rust crate | $(grep -A1 '^name = "laravel-rust"$' "$ROOT/laravel-rust/Cargo.lock" | sed -n 's/version = //p' | tr -d '"') |"
  echo "| go.laravel.com module | $(awk '/go.laravel.com /{print $2; exit}' "$ROOT/laravel-go/go.mod") |"
  echo "| Load generator | bench/load (Go net/http client, closed loop, keep-alive), runs on the same machine |"
  echo
  echo "## Build and runtime configuration"
  echo
  echo "| Item | Rust | Go |"
  echo "| --- | --- | --- |"
  echo "| Build | \`cargo build --release\` (skeleton profile: opt-level 3, no LTO) | \`go build -trimpath -ldflags='-s -w'\` |"
  echo "| Allocator / GC | mimalloc (skeleton default) | Go GC, GOGC=${GOGC:-100 (default)} |"
  echo "| Runtime threads | Tokio multi-thread, one worker per core (default) | GOMAXPROCS=${GOMAXPROCS:-$(sysctl -n hw.ncpu) (default)} |"
  echo "| APP_ENV / APP_DEBUG / APP_URL | production / false / http://127.0.0.1 | production / false / http://127.0.0.1 |"
  echo "| LOG_LEVEL | warning | warning |"
  echo "| Database / Redis | not used by benchmarked routes | not used by benchmarked routes |"
  echo
  echo "## Variables that can move the numbers"
  echo
  echo "- **Thermals**: a fanless laptop throttles under sustained all-core load; runs alternate Rust/Go and pause between rounds to spread this evenly."
  echo "- **Power**: battery vs charger can change sustained clocks; the power source above is what this run used."
  echo "- **Heterogeneous cores**: macOS decides whether a thread lands on a performance or efficiency core; high-concurrency results include that scheduling."
  echo "- **Shared host**: the load generator and the server compete for the same cores, which compresses high-concurrency throughput for both stacks."
  echo "- **Background processes**: anything else using CPU (IDE indexing, browsers, Spotlight) adds noise; load average is recorded above."
  echo "- **Framework defaults**: both apps are measured as the skeleton ships, so middleware, logging and allocator choices are part of the result."
  echo "- **Beta software**: both frameworks are v0.x; numbers describe v0.2.0 only."
} > "$OUT"
echo "wrote $OUT"
