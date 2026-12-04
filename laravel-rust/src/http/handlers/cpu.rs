use std::hint::black_box;

use laravel::prelude::*;
use laravel::task;
use serde::Serialize;
use serde_json::{Value, json};

use crate::actions::cpu;

pub async fn fib() -> Json<Value> {
    respond(cpu::fib(black_box(cpu::FIB_N)))
}

pub async fn sieve() -> Json<Value> {
    respond(cpu::count_primes(black_box(cpu::SIEVE_LIMIT)))
}

pub async fn sha256() -> Json<Value> {
    respond(cpu::sha256_chain(black_box(cpu::SHA_ROUNDS)))
}

pub async fn json() -> Json<Value> {
    respond(cpu::encode_members(black_box(cpu::JSON_ITEMS)))
}

pub async fn fib_offloaded() -> laravel::Result<Json<Value>> {
    offload(|| cpu::fib(black_box(cpu::FIB_N))).await
}

pub async fn sieve_offloaded() -> laravel::Result<Json<Value>> {
    offload(|| cpu::count_primes(black_box(cpu::SIEVE_LIMIT))).await
}

pub async fn sha256_offloaded() -> laravel::Result<Json<Value>> {
    offload(|| cpu::sha256_chain(black_box(cpu::SHA_ROUNDS))).await
}

pub async fn json_offloaded() -> laravel::Result<Json<Value>> {
    offload(|| cpu::encode_members(black_box(cpu::JSON_ITEMS))).await
}

fn respond(result: impl Serialize) -> Json<Value> {
    Json(json!({ "result": result }))
}

// Tokio workers must not be held by CPU-bound work, or other requests on that worker stall...
async fn offload<T>(work: impl FnOnce() -> T + Send + 'static) -> laravel::Result<Json<Value>>
where
    T: Serialize + Send + 'static,
{
    Ok(respond(task::spawn_blocking(work).await?))
}
