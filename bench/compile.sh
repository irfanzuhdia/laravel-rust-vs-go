#!/usr/bin/env bash
# Measures compile times for both skeletons with the same steps.
# Usage: bench/compile.sh rust|go [cold]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/bench/results"
mkdir -p "$OUT"
which="$1"; cold="${2:-}"

bump() { echo "// bump $(date +%s%N)" >> "$1"; }

t() { # label, command...
  local label="$1"; shift
  local start end
  start=$(perl -MTime::HiRes=time -e 'printf "%.3f", time')
  "$@" >/dev/null 2>"$OUT/$which-$label.log" || { echo "$which $label FAILED (see $OUT/$which-$label.log)"; tail -30 "$OUT/$which-$label.log"; exit 1; }
  end=$(perl -MTime::HiRes=time -e 'printf "%.3f", time')
  printf "%s,%s,%.2f\n" "$which" "$label" "$(echo "$end - $start" | bc)" | tee -a "$OUT/compile.csv"
}

case "$which" in
  rust)
    cd "$ROOT/laravel-rust"
    # Cold = dependencies downloaded from crates.io for the first time.
    [[ "$cold" == cold ]] && t cold_dev cargo build
    cargo clean -q
    t clean_dev cargo build
    bump src/routes/api.rs
    t incr_dev cargo build
    t clean_release cargo build --release
    bump src/routes/api.rs
    t incr_release cargo build --release
    sed -i '' '/^\/\/ bump /d' src/routes/api.rs
    bin="$(cargo metadata --format-version 1 --no-deps | python3 -c 'import json,sys;print(json.load(sys.stdin)["target_directory"])')/release/laravel-rust-skeleton"
    ;;
  go)
    cd "$ROOT/laravel-go"
    export GOCACHE="$ROOT/.cache/gocache" GOFLAGS=-trimpath
    [[ "$cold" == cold ]] && { rm -rf "$GOCACHE"; t cold_dev go build -o "$ROOT/.cache/app-go" .; }
    rm -rf "$GOCACHE"
    t clean_dev go build -o "$ROOT/.cache/app-go" .
    bump routes/api.go
    t incr_dev go build -o "$ROOT/.cache/app-go" .
    rm -rf "$GOCACHE"
    t clean_release go build -ldflags="-s -w" -o "$ROOT/.cache/app-go" .
    bump routes/api.go
    t incr_release go build -ldflags="-s -w" -o "$ROOT/.cache/app-go" .
    sed -i '' '/^\/\/ bump /d' routes/api.go
    bin="$ROOT/.cache/app-go"
    ;;
esac
printf "%s,binary_mb,%.1f\n" "$which" "$(echo "$(stat -f %z "$bin") / 1048576" | bc -l)" | tee -a "$OUT/compile.csv"
