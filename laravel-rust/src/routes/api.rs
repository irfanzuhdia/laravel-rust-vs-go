use laravel::prelude::*;
use serde_json::json;

use crate::http::handlers::cpu;

pub fn routes(route: &mut Router) {
    route.get("/version", async || Json(json!({ "laravel": laravel::VERSION })));

    route.get("/cpu/fib", cpu::fib);
    route.get("/cpu/sieve", cpu::sieve);
    route.get("/cpu/sha256", cpu::sha256);
    route.get("/cpu/json", cpu::json);

    route.get("/cpu/offloaded/fib", cpu::fib_offloaded);
    route.get("/cpu/offloaded/sieve", cpu::sieve_offloaded);
    route.get("/cpu/offloaded/sha256", cpu::sha256_offloaded);
    route.get("/cpu/offloaded/json", cpu::json_offloaded);

    route.fallback(async || laravel::abort(404));
}
