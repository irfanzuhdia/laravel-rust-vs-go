# Test environment

Captured: 2026-12-04T14:06:59Z (phase: after)

## Machine

| Item | Value |
| --- | --- |
| Model | MacBook Air (Mac17,3) |
| Chip | Apple M5 |
| Cores | 10 (4 Super and 6 Efficiency) |
| Memory | 16 GB |
| OS | macOS 27.2.1 (26B131), arm64 |
| Power source | AC Power — 72%; charging |
| Low Power Mode | off |
| Thermal warnings | none recorded |
| Load average at capture |  20.51 15.46 14.36  |

## Toolchains

| Item | Value |
| --- | --- |
| Rust | rustc 1.100.1 (20ddd0171 2026-11-25) (pinned by rust-toolchain.toml) |
| Cargo | cargo 1.100.1 (3acc79c0c 2026-11-05) |
| Go | go version go1.27.4 darwin/arm64 (pinned by go.mod toolchain line) |
| laravel-rust crate | 0.2.0 |
| go.laravel.com module | go.laravel.com |
| Load generator | bench/load (Go net/http client, closed loop, keep-alive), runs on the same machine |

## Build and runtime configuration

| Item | Rust | Go |
| --- | --- | --- |
| Build | `cargo build --release` (skeleton profile: opt-level 3, no LTO) | `go build -trimpath -ldflags='-s -w'` |
| Allocator / GC | mimalloc (skeleton default) | Go GC, GOGC=100 (default) |
| Runtime threads | Tokio multi-thread, one worker per core (default) | GOMAXPROCS=10 (default) |
| APP_ENV / APP_DEBUG / APP_URL | production / false / http://127.0.0.1 | production / false / http://127.0.0.1 |
| LOG_LEVEL | warning | warning |
| Database / Redis | not used by benchmarked routes | not used by benchmarked routes |

## Variables that can move the numbers

- **Thermals**: a fanless laptop throttles under sustained all-core load; runs alternate Rust/Go and pause between rounds to spread this evenly.
- **Power**: battery vs charger can change sustained clocks; the power source above is what this run used.
- **Heterogeneous cores**: macOS decides whether a thread lands on a performance or efficiency core; high-concurrency results include that scheduling.
- **Shared host**: the load generator and the server compete for the same cores, which compresses high-concurrency throughput for both stacks.
- **Background processes**: anything else using CPU (IDE indexing, browsers, Spotlight) adds noise; load average is recorded above.
- **Framework defaults**: both apps are measured as the skeleton ships, so middleware, logging and allocator choices are part of the result.
- **Beta software**: both frameworks are v0.x; numbers describe v0.2.0 only.
