// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright 2026 Drake Stapleton (AIEN / aien-dev)
//
// Unoptimized framework-style external Rust baseline strictly for Track 3 H5
// Turing yield contrast against build/h5-eval-om. Uses dynamic HashMap string
// keyed transition lookups and per-event heap allocations while emitting
// byte-for-byte identical TVS1 mode=2 logits.

use std::collections::HashMap;
use std::env;
use std::fs::File;
use std::io::{Read, Write};
use std::process;

const N_EV: usize = 2048;
const K_SYM: usize = 256;

fn build_class_table() -> HashMap<String, i64> {
    let mut table = HashMap::new();
    for pred_c in 0..8usize {
        for c in 0..8usize {
            let dist = c.wrapping_sub(pred_c) & 7;
            let base_s = if dist == 0 {
                1400i64
            } else if dist == 1 {
                300i64
            } else if dist == 2 {
                -200i64
            } else {
                -1200i64
            };
            for sub_band in 0..2usize {
                let adj = if sub_band == 0 { 600i64 } else { -400i64 };
                let key = format!("{}:{}:{}", pred_c, c, sub_band);
                table.insert(key, base_s + adj);
            }
        }
    }
    table
}

fn read_u32_le(b: &[u8], off: usize) -> u32 {
    u32::from_le_bytes([b[off], b[off + 1], b[off + 2], b[off + 3]])
}

fn run_eval(data_path: &str, out_path: &str, iters: usize) -> Result<u64, String> {
    if iters == 0 {
        return Err("iters must be >= 1".to_string());
    }
    let mut f = File::open(data_path).map_err(|e| format!("open {}: {}", data_path, e))?;
    let mut hdr_and_syms = vec![0u8; 4112];
    f.read_exact(&mut hdr_and_syms)
        .map_err(|e| format!("read {}: {}", data_path, e))?;

    if &hdr_and_syms[0..4] != b"TVD1" {
        return Err("bad TVD1 magic".to_string());
    }
    let k = read_u32_le(&hdr_and_syms, 8) as usize;
    let n = read_u32_le(&hdr_and_syms, 12) as usize;
    if k != K_SYM || n != N_EV {
        return Err(format!("unexpected shape K={} N={}", k, n));
    }

    let mut syms = Vec::with_capacity(N_EV);
    for t in 0..N_EV {
        let off = 16 + t * 2;
        syms.push(u16::from_le_bytes([hdr_and_syms[off], hdr_and_syms[off + 1]]));
    }

    let table = build_class_table();
    let mut chk = 0u64;
    let mut final_rows: Vec<Vec<i32>> = Vec::new();

    for it in 0..iters {
        let write_out = it == iters - 1;
        let mut acc = 0u64;
        let mut prev_cls = 0usize;
        let mut prev_sym = 0usize;
        if write_out {
            final_rows = Vec::with_capacity(N_EV);
        }

        for t in 0..N_EV {
            let pred_c = (prev_cls + 1) & 7;
            let mut row = Vec::with_capacity(K_SYM);
            for kv in 0..K_SYM {
                let c = kv >> 5;
                let sub_band = if (kv & 31) < 16 { 0usize } else { 1usize };
                let key = format!("{}:{}:{}", pred_c, c, sub_band);
                let base_s = *table.get(&key).unwrap_or(&-1200i64);
                let mix_t = (((kv ^ prev_sym) & 15) as i64) - 7;
                let mut sc = base_s + mix_t * 8;
                if sc > 2500 {
                    sc = 2500;
                } else if sc < -2500 {
                    sc = -2500;
                }
                acc = acc.wrapping_add((sc as i64) as u64);
                row.push(sc as i32);
            }
            if write_out {
                final_rows.push(row);
            }
            let sym = syms[t] as usize;
            prev_sym = sym & 255;
            prev_cls = sym >> 5;
        }
        chk ^= acc;
    }

    let mut out = File::create(out_path).map_err(|e| format!("create {}: {}", out_path, e))?;
    let mut hdr = Vec::with_capacity(20);
    hdr.extend_from_slice(b"TVS1");
    hdr.extend_from_slice(&1u32.to_le_bytes());
    hdr.extend_from_slice(&2u32.to_le_bytes());
    hdr.extend_from_slice(&(K_SYM as u32).to_le_bytes());
    hdr.extend_from_slice(&(N_EV as u32).to_le_bytes());
    out.write_all(&hdr)
        .map_err(|e| format!("write hdr: {}", e))?;

    let mut chunk = Vec::with_capacity(K_SYM * 4);
    for row in &final_rows {
        chunk.clear();
        for &val in row {
            chunk.extend_from_slice(&val.to_le_bytes());
        }
        out.write_all(&chunk)
            .map_err(|e| format!("write row: {}", e))?;
    }
    Ok(chk % 10)
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() != 4 {
        eprintln!("usage: h5-eval-rs-boxed <data.bin> <out.tvs> <iters>");
        process::exit(2);
    }
    let iters: usize = args[3].parse().unwrap_or(0);
    match run_eval(&args[1], &args[2], iters) {
        Ok(digit) => println!("{}", digit),
        Err(msg) => {
            eprintln!("error: {}", msg);
            process::exit(1);
        }
    }
}
