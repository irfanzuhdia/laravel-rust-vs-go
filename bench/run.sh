#!/usr/bin/env bash
# Runs the CPU-bound HTTP benchmark against both release binaries.
# Usage: bench/run.sh                          (full run, ~20 min)
#        DURATION=2s WARMUP=1s ROUNDS=1 COOLDOWN=0 bench/run.sh   (smoke run)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/bench/results"
CACHE="$ROOT/.cache"
DURATION="${DURATION:-8s}"
WARMUP="${WARMUP:-2s}"
ROUNDS="${ROUNDS:-3}"
COOLDOWN="${COOLDOWN:-3}"
RUNS="$OUT/runs.jsonl"
mkdir -p "$OUT" "$CACHE"

# APP_URL must match the Host header: production mode enables TrustHosts in both frameworks...
export APP_ENV=production APP_DEBUG=false LOG_LEVEL=warning APP_URL=http://127.0.0.1

echo "building release binaries..."
(cd "$ROOT/laravel-rust" && cargo build --release -q)
(cd "$ROOT/laravel-go" && GOFLAGS=-trimpath go build -ldflags='-s -w' -o "$CACHE/app-go" .)
(cd "$ROOT/bench/load" && GOTOOLCHAIN=local go build -o "$CACHE/load" .)
RUST_BIN="$ROOT/laravel-rust/target/release/laravel-rust-skeleton"
GO_BIN="$CACHE/app-go"

"$ROOT/bench/env.sh" before

pids=()
cleanup() { for p in "${pids[@]:-}"; do [[ -n "$p" ]] && kill "$p" 2>/dev/null; done; return 0; }
trap cleanup EXIT

nap() { perl -e "select(undef,undef,undef,$1)"; }
wait_up() { for _ in $(seq 1 500); do curl -sf "localhost:$1/up" >/dev/null && return 0; nap 0.01; done; return 1; }
stop() { kill "$1" 2>/dev/null || true; while kill -0 "$1" 2>/dev/null; do nap 0.05; done; }
now_ms() { perl -MTime::HiRes=time -e 'printf "%d", time*1000'; }
rss_mb() { echo "scale=1; $(ps -o rss= -p "$1" | tr -d ' ') / 1024" | bc; }

start() { # name bin dir port -> echoes pid
  (cd "$3" && SERVER_PORT="$4" exec "$2" </dev/null >"$CACHE/$1.log" 2>&1) >/dev/null 2>&1 &
  echo $!
}

# Startup time and idle memory: five cold starts each, alternating.
echo "stack,round,startup_ms,idle_rss_mb" > "$OUT/startup.csv"
for round in 1 2 3 4 5; do
  for stack in rust go; do
    bin=$([[ $stack == rust ]] && echo "$RUST_BIN" || echo "$GO_BIN")
    t0=$(now_ms); pid=$(start "$stack" "$bin" "$ROOT/laravel-$stack" 8199); wait_up 8199; t1=$(now_ms)
    nap 0.5
    echo "$stack,$round,$((t1 - t0)),$(rss_mb "$pid")" | tee -a "$OUT/startup.csv"
    stop "$pid"
  done
done

RUST_PID=$(start rust "$RUST_BIN" "$ROOT/laravel-rust" 8101); pids+=("$RUST_PID")
GO_PID=$(start go "$GO_BIN" "$ROOT/laravel-go" 8102); pids+=("$GO_PID")
wait_up 8101; wait_up 8102

target_url() { # target endpoint
  case "$1" in
    rust) echo "http://127.0.0.1:8101/api/$2" ;;
    rust-offloaded) echo "http://127.0.0.1:8101/api/${2/cpu\//cpu/offloaded/}" ;;
    go) echo "http://127.0.0.1:8102/api/$2" ;;
  esac
}
target_pid() { [[ $1 == go ]] && echo "$GO_PID" || echo "$RUST_PID"; }

measure() { # target endpoint concurrency round [scenario]
  local target=$1 endpoint=$2 c=$3 round=$4 scenario=${5:-solo}
  local pid url peak sampler res
  pid=$(target_pid "$target"); url=$(target_url "$target" "$endpoint")
  ( while :; do rss_mb "$pid"; nap 0.25; done ) > "$CACHE/rss.samples" 2>/dev/null &
  sampler=$!
  res=$("$CACHE/load" -url "$url" -c "$c" -d "$DURATION" -w "$WARMUP")
  kill "$sampler" 2>/dev/null || true; wait "$sampler" 2>/dev/null || true
  peak=$(sort -n "$CACHE/rss.samples" | tail -1)
  python3 -c 'import json,sys; r=json.loads(sys.argv[1]); r.pop("sample",None); r.update(target=sys.argv[2], endpoint=sys.argv[3], round=int(sys.argv[4]), scenario=sys.argv[5], peak_rss_mb=float(sys.argv[6] or 0), loadavg=float(sys.argv[7])); print(json.dumps(r))' \
    "$res" "$target" "$endpoint" "$round" "$scenario" "${peak:-0}" "$(sysctl -n vm.loadavg | awk '{print $2}')" | tee -a "$RUNS"
  sleep "$COOLDOWN"
}

: > "$RUNS"
for round in $(seq 1 "$ROUNDS"); do
  for endpoint in version cpu/fib cpu/sieve cpu/sha256 cpu/json; do
    for c in 1 10; do
      targets="rust rust-offloaded go"
      [[ $endpoint == version ]] && targets="rust go"
      # Reverse the start order on even rounds so thermal drift doesn't always hit the same stack...
      (( round % 2 == 0 )) && targets=$(echo "$targets" | tr ' ' '\n' | tail -r | tr '\n' ' ')
      for target in $targets; do measure "$target" "$endpoint" "$c" "$round"; done
    done
  done
done

# Interference: 10 connections saturate fib while one client measures /api/version latency.
for round in $(seq 1 "$ROUNDS"); do
  for target in rust rust-offloaded go; do
    "$CACHE/load" -url "$(target_url "$target" cpu/fib)" -c 10 -d "$(( ${DURATION%s} + ${WARMUP%s} + 2 ))s" -w 0s >/dev/null &
    bg=$!
    sleep 1
    measure "$([[ $target == go ]] && echo go || echo rust)" version 1 "$round" "under-fib-load:$target"
    wait "$bg" 2>/dev/null || true
  done
done

"$ROOT/bench/env.sh" after
echo "done -> $RUNS"
