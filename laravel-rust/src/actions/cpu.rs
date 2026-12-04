use serde::Serialize;
use sha2::{Digest, Sha256};

pub const FIB_N: u32 = 30;
pub const SIEVE_LIMIT: usize = 2_000_000;
pub const SHA_ROUNDS: u32 = 20_000;
pub const JSON_ITEMS: u64 = 1_000;

pub fn fib(n: u32) -> u64 {
    if n < 2 { n as u64 } else { fib(n - 1) + fib(n - 2) }
}

pub fn count_primes(limit: usize) -> usize {
    let mut composite = vec![false; limit + 1];
    let mut count = 0;

    for i in 2..=limit {
        if composite[i] {
            continue;
        }
        count += 1;

        let mut multiple = i * i;
        while multiple <= limit {
            composite[multiple] = true;
            multiple += i;
        }
    }

    count
}

pub fn sha256_chain(rounds: u32) -> String {
    let mut digest = [0u8; 32];

    for _ in 0..rounds {
        let next = Sha256::digest(digest);
        digest.copy_from_slice(&next);
    }

    digest.iter().map(|byte| format!("{byte:02x}")).collect()
}

#[derive(Serialize)]
struct Member {
    id: u64,
    name: String,
    email: String,
    score: u64,
    active: bool,
    tags: [&'static str; 3],
}

pub fn encode_members(count: u64) -> usize {
    let members: Vec<Member> = (0..count)
        .map(|id| Member {
            id,
            name: format!("Member {id}"),
            email: format!("member{id}@example.com"),
            score: id * 7 % 1000,
            active: id % 2 == 0,
            tags: ["alpha", "beta", "gamma"],
        })
        .collect();

    serde_json::to_vec(&members).map_or(0, |bytes| bytes.len())
}
