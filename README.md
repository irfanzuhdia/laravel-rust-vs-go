# Laravel Rust vs Laravel Go: a hands-on comparison

Laravel shipped two new frameworks in the first week of December 2026: **Laravel Rust** (beta, Dec 1) and **Laravel Go** (beta, Dec 2). Both carry Laravel's ideas (routing, models, queues, validation, Inertia) into a compiled language. This repo puts the two official skeletons side by side, adds the same CPU-heavy endpoints to each, and measures:

- **Speed**: throughput and latency of CPU-bound requests, plus head-of-line blocking
- **Compile**: cold, clean and incremental builds, binary size, disk usage
- **Code complexity and AI ergonomics**: how much code and how many concepts the same feature takes, and how an AI agent fared writing it
- **Runtime footprint**: memory and startup

Everything here was run on one laptop on 2026-12-04, against **v0.2.0 of both frameworks**. Both are pre-1.0 betas, so treat this as a snapshot.

## TL;DR

| | Laravel Rust | Laravel Go |
| --- | --- | --- |
| CPU-bound throughput (10 clients) | **1.1× to 4.0× faster** | baseline |
| Biggest runtime gap | JSON encoding: 4.0× (serde vs `encoding/json/v2`) | |
| Closest result | sieve (memory-bound loop): tie within noise | |
| Peak memory under load | **lower on every endpoint** | 1.3× to 2.9× Rust's |
| Clean release build | 134 s | **20 s (6.7× faster)** |
| Incremental release build | 4.6 s | **0.3 s (16× faster)** |
| Build artifacts on disk | 3.0 GB | **0.5 GB** |
| Dependencies resolved | 448 crates | **62 modules** |
| First compile of our code | 1 borrow-checker error | **compiled and vetted first try** |
| Traps a newcomer (or an AI) can fall into | must offload CPU work with `spawn_blocking` | none specific to this workload |

**In one sentence:** Rust buys you up to 4× on CPU-heavy work and less memory, and you pay for it in compile time, disk, and the amount of language you must understand. Go gives you a much faster edit-compile loop and fewer ways to get it subtly wrong, while staying within 1.1× to 1.8× of Rust on most of these workloads.

For a typical CRUD app, neither number may matter: the database is usually the bottleneck, not the language. These benchmarks deliberately avoid the database so the language and framework are the only variables.

## What was compared

| | Rust | Go |
| --- | --- | --- |
| Skeleton | [`laravel/rust`](https://github.com/laravel/rust) at `v0.2.0` | [`laravel/go`](https://github.com/laravel/go) at `v0.2.0` |
| Framework | `laravel-rust` 0.2.0 (Axum + Tokio) | `go.laravel.com` v0.2.0 (`net/http` + goroutines) |
| Toolchain | Rust 1.100.1 (skeleton needs ≥ 1.99) | Go 1.27.4 (skeleton needs ≥ 1.27) |
| Build | `cargo build --release` (skeleton profile) | `go build -trimpath -ldflags='-s -w'` |

Both skeletons are vendored unchanged ([`laravel-rust/`](laravel-rust), [`laravel-go/`](laravel-go)). The only additions are the toolchain pins, a committed `Cargo.lock`, and the benchmark code below.

### Workloads

Four endpoints, with identical constants and verified identical output (`fib` = 832040, primes = 148933, the same SHA-256 hex, and the same 121,061-byte JSON):

| Endpoint | Work | What it stresses |
| --- | --- | --- |
| `GET /api/cpu/fib` | naive recursive `fib(30)` | function-call overhead, compiler optimisation |
| `GET /api/cpu/sieve` | count primes below 2,000,000 | tight loops, a 2 MB allocation per request |
| `GET /api/cpu/sha256` | SHA-256 chained 20,000 times | crypto library (`sha2` crate vs Go stdlib) |
| `GET /api/cpu/json` | build and serialise 1,000 records | serializer (`serde_json` vs `encoding/json/v2`) |
| `GET /api/version` | tiny JSON | framework overhead baseline |

Rust gets a second variant of each CPU route, `/api/cpu/offloaded/*`, that runs the work through `task::spawn_blocking`, as the Laravel Rust docs recommend for CPU-bound code.

Code: [Rust kernels](laravel-rust/src/actions/cpu.rs) · [Rust handlers](laravel-rust/src/http/handlers/cpu.rs) · [Go kernels](laravel-go/actions/cpu.go) · [Go handlers](laravel-go/handlers/cpu/cpu.go)

## Results

All figures are medians of 3 rounds of 8 seconds each (2 s warm-up), with the start order reversed every other round to spread thermal drift. Full tables: [`bench/results/summary.md`](bench/results/summary.md). Raw data: [`runs.jsonl`](bench/results/runs.jsonl), [`compile.csv`](bench/results/compile.csv), [`startup.csv`](bench/results/startup.csv).

### Throughput with all cores busy (10 concurrent clients)

| Endpoint | Rust req/s | Go req/s | Rust ÷ Go |
| --- | ---: | ---: | ---: |
| `version` (overhead only) | 61,262 | 39,056 | 1.57× |
| `cpu/fib` | 2,478 | 1,544 | 1.60× |
| `cpu/sieve` | 1,044 | 942 | 1.11× (ranges overlap: a tie) |
| `cpu/sha256` | 8,586 | 4,723 | 1.82× |
| `cpu/json` | 17,562 | 4,371 | 4.02× |

### Single-request latency (1 client, p50)

| Endpoint | Rust | Go |
| --- | ---: | ---: |
| `cpu/fib` | 1.61 ms | 2.40 ms |
| `cpu/sieve` | 2.92 ms | 3.12 ms |
| `cpu/sha256` | 0.61 ms | 0.88 ms |
| `cpu/json` | 0.16 ms | 0.48 ms |

Go's tail latency grows faster under load: at 10 clients, `cpu/fib` p99 is 8.7 ms on Rust vs 21.2 ms on Go.

### Head-of-line blocking: a cheap request while the server is saturated

Ten clients hammer `cpu/fib` while one more client times `/api/version`:

| Server | `/version` p50 | p99 |
| --- | ---: | ---: |
| Rust, CPU work inline on Tokio workers | 0.29 ms | 1.78 ms |
| **Rust, CPU work in `spawn_blocking`** | **0.07 ms** | **0.50 ms** |
| Go | 0.33 ms | 3.27 ms |

Offloading changes almost nothing for raw CPU throughput (compare the `offloaded` columns in the summary), but it is what keeps cheap requests fast while expensive ones run. This is the single most important "you have to know this" difference between the two stacks.

### Compile

| Step | Rust | Go | Rust ÷ Go |
| --- | ---: | ---: | ---: |
| Cold debug build (fetch deps + compile) | 45.5 s | 22.5 s | 2.0× |
| Clean debug build (deps cached) | 33.6 s | 22.5 s | 1.5× |
| Incremental debug build (one file) | 1.37 s | 0.74 s | 1.9× |
| Clean release build | 133.8 s | 20.1 s | 6.7× |
| Incremental release build (one file) | 4.58 s | 0.29 s | 15.8× |
| Release binary | 46.7 MB | 33.0 MB | 1.4× |
| Build artifacts on disk | 2.8 GB intermediates + 184 MB `target/` | 543 MB build cache | ~5.5× |

Go's incremental step really rebuilt: the harness appends a real comment instead of `touch`, because Go decides what to rebuild by content hash, not by mtime.

### Memory and startup

| | Rust | Go |
| --- | ---: | ---: |
| Idle RSS | 21.7 MB | 24.3 MB |
| Peak RSS, `cpu/sieve` at 10 clients | 37.0 MB | 107.3 MB |
| Peak RSS, `cpu/json` at 10 clients | 23.7 MB | 46.7 MB |
| Startup to first healthy response (warm) | 26 ms | 28 ms |

Go's garbage collector lets the heap grow between cycles, which shows up most on `sieve` and its 2 MB allocation per request. Rust frees each buffer as soon as the request ends (the skeleton also ships with mimalloc).

## Code complexity and AI ergonomics

### Same feature, side by side

```rust
// Rust: handler that keeps the async runtime responsive
pub async fn fib_offloaded() -> laravel::Result<Json<Value>> {
    offload(|| cpu::fib(black_box(cpu::FIB_N))).await
}

async fn offload<T>(work: impl FnOnce() -> T + Send + 'static) -> laravel::Result<Json<Value>>
where
    T: Serialize + Send + 'static,
{
    Ok(respond(task::spawn_blocking(work).await?))
}
```

```go
// Go: the runtime preempts goroutines, so a plain function is already correct
func Fib(*web.Request) *web.Response {
	return respond(actions.Fib(actions.FibN))
}
```

| Measure | Rust | Go |
| --- | ---: | ---: |
| Benchmark kernels (non-blank, non-comment lines) | 55 | 66 |
| Handlers | 39 (8 handlers: inline + offloaded) | 20 (4 handlers) |
| Skeleton backend code | 30 files, 288 lines | 26 files, 327 lines |
| Framework source behind it | 23 crates (6 proc-macro), ~183k lines | 1 module, ~104k lines + 69k lines of tests |
| Concepts needed for a correct CPU-bound handler | async, extractors, `Send + 'static`, `spawn_blocking`, borrowing | functions, `if err != nil` |

Line counts are similar. The difference is **concept density**: Rust packs more meaning per line (macros like `create!`/`redirect!`, extractor types, trait bounds), and Go spells things out (`if err != nil`, explicit wiring in `bootstrap/app.go`).

### How an AI agent fared

This repo was built by an AI coding agent (Claude) working from each skeleton's docs. One run is an anecdote, not a statistic, but the pattern matches each language's reputation:

- **Both frameworks are unusually AI-ready.** Each skeleton ships a near-identical `AGENTS.md`, 8 agent skills (~5,300 words each), and 69 Markdown docs bundled with the installed package version, with an explicit rule: *never guess the API from Laravel PHP*. That is a good pattern for any framework.
- **Go compiled and passed `go vet` on the first try.** Rust failed once with a borrow-checker error (`E0503`, using `digest` while it was mutably borrowed in the same expression). The compiler message was precise and the fix took one edit. Rust's errors are excellent, but there are more of them to earn.
- **The silent trap is the one that matters.** Running CPU work inline in an async Rust handler *compiles, passes tests, and benchmarks fine in isolation*. It only shows up as latency spikes for other requests under load (see the table above). An agent that does not read the `tasks.md` docs, or a reviewer that does not know Tokio, will ship it. Go has no equivalent trap for this workload.
- **Feedback-loop cost.** An agent iterates by compiling. A 0.3 s Go incremental build against a 4.6 s Rust release rebuild (1.4 s in debug) adds up over dozens of edit-check cycles.

## Pros and cons

### Laravel Rust

**Pros**
- Fastest on every CPU workload here, up to 4× on JSON serialisation.
- Lowest memory under load: Go's peak was 1.3× to 2.9× higher.
- Lower tail latency at saturation (p99 2.5× better on `fib`).
- Strong compile-time guarantees, and precise compiler errors.
- Expressive: extractors, typed validation and macros keep handlers short.

**Cons**
- Slow builds: 134 s clean release, 4.6 s per incremental release build.
- Heavy on disk (~3 GB of build artifacts for an empty skeleton) and dependencies (448 crates, which is also a larger supply-chain surface to audit).
- Async pitfalls: CPU work must be offloaded, or it hurts every other request.
- More language to learn: ownership, lifetimes, trait bounds, macros.
- Needs a recent toolchain (Rust ≥ 1.99). The skeleton does not ship a `Cargo.lock`, so fresh builds can resolve different dependency versions.

### Laravel Go

**Pros**
- Fast builds: 20 s clean, 0.3 s incremental. The edit-compile loop feels like an interpreted language.
- Small dependency tree (62 modules) on the standard library's `net/http`.
- Simple concurrency: preemptive goroutines make the naive handler the correct one.
- Easy to read and review. Explicit wiring and error handling suit teams and AI agents.
- Within 1.1× to 1.8× of Rust on most CPU work, and a tie on memory-bound loops.

**Cons**
- Slower on allocation- and reflection-heavy work: JSON was 3× to 4× slower.
- Higher and spikier memory under load because of the GC (up to 2.9× Rust's peak).
- Worse tail latency at saturation.
- More verbose: `if err != nil` and explicit wiring everywhere.
- Needs Go ≥ 1.27, and v0.2.0 still reports its version as `0.1.0` (see below).

## Lessons learned

1. **Measure the framework you'll ship, not the language.** Both apps were benchmarked as their skeletons ship (middleware, allocator, logging), so the numbers include framework overhead: Rust served the trivial `/api/version` 1.57× faster before any CPU work.
2. **Where Rust's lead comes from depends on the workload.** It is small on a memory-bound loop (sieve, tie), moderate on raw computation (fib, 1.6×), and large where Go uses reflection and the GC (JSON, 4×). *[Inference]* Most of the JSON gap is probably `serde`'s compile-time code generation against `encoding/json/v2`'s reflection, but this repo did not isolate that from `format!` vs `fmt.Sprintf`.
3. **In async Rust, "it compiles" is not "it's correct".** Know when to use `spawn_blocking`. It is the difference between a 0.5 ms and a 1.8 ms p99 for neighbouring requests.
4. **Production mode enforces trusted hosts in both frameworks.** Requests whose `Host` doesn't match `APP_URL` get a `400 Bad Request`. That is a good security default, and it is also the first wall you'll hit behind a proxy or in a load test.
5. **Pin everything in a beta.** Both skeletons need toolchains newer than many machines have. Per-project pins (`rust-toolchain.toml`, the go.mod `toolchain` line) avoid breaking other projects on the same machine.
6. **Upstream rough edges found while doing this** (v0.2.0):
   - `go.laravel.com` v0.2.0 reports `laravel.Version == "0.1.0"` (`internal/version/version.go` was not bumped).
   - The Rust skeleton does not commit `Cargo.lock`.
7. **Benchmark hygiene matters more than tooling.** Content-changing (not `touch`) incremental builds, a dedicated `GOCACHE` for clean builds, identical verified outputs, reversed run order, and medians over rounds each removed a real source of bias here.

## Which one should you pick?

- **Pick Laravel Go** if your team values iteration speed, readability and easy onboarding, if you work heavily with AI agents, or if your app is I/O-bound (most CRUD, ERP and admin apps). You give up some raw speed you probably won't notice behind a database.
- **Pick Laravel Rust** if you have real CPU-heavy paths (serialisation-heavy APIs, crypto, data processing), tight memory budgets (many small containers), or strict tail-latency targets, *and* the team is comfortable with Rust's async model and longer builds.
- **Either way**, profile first. In a typical Laravel-style app the database round-trips, N+1 queries and missing indexes will dominate both of these numbers.

## Limitations

- **One machine**: a fanless MacBook Air (Apple M5, 4 performance + 6 efficiency cores, 16 GB). Fanless means thermal throttling under sustained load, and macOS decides which core type each thread runs on. See [`environment.md`](bench/results/environment.md).
- **Shared host and background noise**: the load generator runs on the same machine, and macOS system daemons (media analysis, Spotlight) were active. Load average reached ~20 and is recorded per run. Round-to-round variation was up to 17% on `fib` at 1 client and under 10% elsewhere.
- **Power**: compile timings were taken on battery, and the HTTP benchmark on AC power.
- **CPU only**: no database, cache, or I/O workloads, by design.
- **Betas**: v0.2.0 of both frameworks, three days after release. APIs and performance will change.
- **AI observations are n=1**.

## Reproduce

Requirements: Rust (rustup), Go ≥ 1.26 (the go.mod `toolchain` line fetches 1.27.4), macOS or Linux, about 4 GB free disk.

```bash
cp laravel-rust/.env.example laravel-rust/.env
cp laravel-go/.env.example laravel-go/.env
# Generate a key for each app and set APP_KEY in its .env:
(cd laravel-rust && cargo run --release -- key:generate --show)
(cd laravel-go && go run . key:generate --show)

bench/compile.sh rust cold
bench/compile.sh go cold
bench/run.sh
python3 bench/summarize.py
```

`bench/run.sh` takes about 20 minutes. For a quick smoke run: `DURATION=2s WARMUP=1s ROUNDS=1 COOLDOWN=0 bench/run.sh`.

| Path | Purpose |
| --- | --- |
| [`bench/compile.sh`](bench/compile.sh) | Cold, clean, incremental and release build timings |
| [`bench/run.sh`](bench/run.sh) | Startup, throughput, latency, memory and head-of-line scenarios |
| [`bench/load/`](bench/load/main.go) | Dependency-free closed-loop HTTP load generator |
| [`bench/env.sh`](bench/env.sh) | Snapshot of the machine, toolchains and configuration |
| [`bench/summarize.py`](bench/summarize.py) | Medians into `summary.md` |

## Sources

- [Introducing Laravel Go](https://laravel.com/blog/introducing-laravel-for-go) (Laravel blog)
- [Laravel Rust benchmark](https://laravel.com/blog/laravel-rust-benchmark) (Laravel blog; Laravel's own figures, run on Laravel Cloud)
- [laravel/rust](https://github.com/laravel/rust) and [laravel/go](https://github.com/laravel/go) skeleton repositories
- [Laravel PHP vs Go vs Rust on one core each](https://dev.to/fajarhide/laravel-php-vs-laravel-go-vs-laravel-rust-i-ran-laravels-own-benchmark-on-one-core-each-3mf) (independent, DEV Community)
- [8 real-world benchmarks, 100k rows](https://dev.to/yichokd/laravel-rust-vs-laravel-go-vs-laravel-php-8-real-world-benchmarks-100k-rows-j8) (independent, DEV Community)
- [The complete guide to Laravel Go](https://flaviocopes.com/laravel-go/) (Flavio Copes)

Independent build-time reports vary widely (for example 8.7 s Go / 19.4 s Rust cold on an M4 versus minutes on a single cloud core). The direction is consistent with this repo; the magnitude depends heavily on hardware.

## License

The vendored skeletons in `laravel-rust/` and `laravel-go/` are © Taylor Otwell, MIT licensed (see each directory's `LICENSE.md`).
