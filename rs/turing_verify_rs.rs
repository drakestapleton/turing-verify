// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Drake Stapleton (AIEN / aien-dev)
// rs/turing_verify_rs.rs: Independent zero-dependency Rust second verifier.
// Compiles with `rustc -O rs/turing_verify_rs.rs -o build/turing-verify-rs` (std only).

use std::collections::BinaryHeap;
use std::cmp::Ordering;
use std::convert::TryInto;
use std::env;
use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use std::process;

const K_MIN: usize = 2;
const K_MAX: usize = 4096;
const N_MAX: usize = 1_000_000;
const Q_ONE: u64 = 65_536;
const RC_TOP: u64 = 1 << 24;
const RANS_L: u64 = 1 << 23;
const RANS_MAX: u64 = 1 << 31;

struct Sha256 {
    st: [u32; 8],
    buf: [u8; 64],
    blen: usize,
    tot: u64,
}

impl Sha256 {
    const K: [u32; 64] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ];

    fn new() -> Self {
        Self {
            st: [
                0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
            ],
            buf: [0u8; 64],
            blen: 0,
            tot: 0,
        }
    }

    fn compress(&mut self) {
        let mut w = [0u32; 64];
        for i in 0..16 {
            let o = i * 4;
            w[i] = u32::from_be_bytes([self.buf[o], self.buf[o + 1], self.buf[o + 2], self.buf[o + 3]]);
        }
        for i in 16..64 {
            let s0 = w[i - 15].rotate_right(7) ^ w[i - 15].rotate_right(18) ^ (w[i - 15] >> 3);
            let s1 = w[i - 2].rotate_right(17) ^ w[i - 2].rotate_right(19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16].wrapping_add(s0).wrapping_add(w[i - 7]).wrapping_add(s1);
        }
        let mut v = self.st;
        for i in 0..64 {
            let s1 = v[4].rotate_right(6) ^ v[4].rotate_right(11) ^ v[4].rotate_right(25);
            let ch = (v[4] & v[5]) ^ ((!v[4]) & v[6]);
            let t1 = v[7].wrapping_add(s1).wrapping_add(ch).wrapping_add(Self::K[i]).wrapping_add(w[i]);
            let s0 = v[0].rotate_right(2) ^ v[0].rotate_right(13) ^ v[0].rotate_right(22);
            let maj = (v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2]);
            let t2 = s0.wrapping_add(maj);
            v[7] = v[6];
            v[6] = v[5];
            v[5] = v[4];
            v[4] = v[3].wrapping_add(t1);
            v[3] = v[2];
            v[2] = v[1];
            v[1] = v[0];
            v[0] = t1.wrapping_add(t2);
        }
        for i in 0..8 {
            self.st[i] = self.st[i].wrapping_add(v[i]);
        }
    }

    fn update(&mut self, data: &[u8]) {
        for &b in data {
            self.buf[self.blen] = b;
            self.blen += 1;
            self.tot += 1;
            if self.blen == 64 {
                self.compress();
                self.blen = 0;
            }
        }
    }

    fn finish(mut self) -> [u8; 32] {
        let bits = self.tot * 8;
        self.update(&[0x80]);
        while self.blen != 56 {
            self.update(&[0]);
        }
        self.update(&bits.to_be_bytes());
        let mut out = [0u8; 32];
        for (i, w) in self.st.iter().enumerate() {
            out[i * 4..i * 4 + 4].copy_from_slice(&w.to_be_bytes());
        }
        out
    }
}

fn hex_str(b: &[u8; 32]) -> String {
    let mut s = String::with_capacity(64);
    for &x in b {
        s.push_str(&format!("{:02x}", x));
    }
    s
}

fn refuse(msg: &str) -> ! {
    eprintln!("{}", msg);
    process::exit(2);
}

struct Profile {
    version: String,
    sha: [u8; 32],
    k: usize,
    n: usize,
    lb: i64,
    lm: i64,
    co: i64,
    ro: i64,
    eu: u64,
    ei: u64,
    em: u64,
    anchor: String,
    dsha: String,
    bsha: String,
    csha: String,
}

fn is_hex64(s: &str) -> bool {
    s.len() == 64 && s.bytes().all(|c| matches!(c, b'0'..=b'9' | b'a'..=b'f'))
}

fn parse_profile(path: &str) -> Profile {
    let raw = std::fs::read(path).unwrap_or_else(|_| refuse("REFUSED_IO: cannot read profile"));
    if raw.len() >= 16384 {
        refuse("REFUSED_PROFILE: profile too large");
    }
    let mut hasher = Sha256::new();
    hasher.update(&raw);
    let sha = hasher.finish();
    let txt = String::from_utf8(raw).unwrap_or_else(|_| refuse("REFUSED_PROFILE: invalid utf8"));

    let mut ver = None;
    let mut k = None;
    let mut n = None;
    let mut lb = None;
    let mut lm = None;
    let mut co = None;
    let mut ro = None;
    let mut eu = None;
    let mut ei = None;
    let mut em = None;
    let mut anc = None;
    let mut dsha = None;
    let mut bsha = None;
    let mut csha = None;

    for line in txt.lines() {
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let (key, val) = line.split_once('=').unwrap_or_else(|| refuse("REFUSED_PROFILE: missing ="));
        match key {
            "profile_version" => {
                if val.is_empty() || val.len() > 127 {
                    refuse("REFUSED_PROFILE: bad profile_version");
                }
                ver = Some(val.to_string());
            }
            "alphabet_size" => {
                let v: usize = val.parse().unwrap_or_else(|_| refuse("REFUSED_PROFILE: bad K"));
                if !(K_MIN..=K_MAX).contains(&v) {
                    refuse("REFUSED_PROFILE: K out of range");
                }
                k = Some(v);
            }
            "n_events" => {
                let v: usize = val.parse().unwrap_or_else(|_| refuse("REFUSED_PROFILE: bad N"));
                if v == 0 || v > N_MAX {
                    refuse("REFUSED_PROFILE: N out of range");
                }
                n = Some(v);
            }
            "l_b_bits" => {
                let v: i64 = val.parse().unwrap_or_else(|_| refuse("REFUSED_PROFILE: bad l_b_bits"));
                if v < 0 { refuse("REFUSED_PROFILE: negative l_b_bits"); }
                lb = Some(v);
            }
            "l_m_bits" => {
                let v: i64 = val.parse().unwrap_or_else(|_| refuse("REFUSED_PROFILE: bad l_m_bits"));
                if v < 0 { refuse("REFUSED_PROFILE: negative l_m_bits"); }
                lm = Some(v);
            }
            "coder_overhead_const_bits" => {
                let v: i64 = val.parse().unwrap_or_else(|_| refuse("REFUSED_PROFILE: bad co"));
                if v < 0 { refuse("REFUSED_PROFILE: negative co"); }
                co = Some(v);
            }
            "coder_overhead_per_event_ppm" => {
                let v: i64 = val.parse().unwrap_or_else(|_| refuse("REFUSED_PROFILE: bad ro"));
                if v < 0 { refuse("REFUSED_PROFILE: negative ro"); }
                ro = Some(v);
            }
            "energy_eval_uj" => eu = Some(val.parse().unwrap_or_else(|_| refuse("REFUSED_PROFILE: bad eu"))),
            "energy_iab_ppm" => ei = Some(val.parse().unwrap_or_else(|_| refuse("REFUSED_PROFILE: bad ei"))),
            "energy_iab_max_ppm" => em = Some(val.parse().unwrap_or_else(|_| refuse("REFUSED_PROFILE: bad em"))),
            "temporal_anchor" => {
                if val.is_empty() || val.len() > 255 {
                    refuse("REFUSED_PROFILE: bad anchor");
                }
                anc = Some(val.to_string());
            }
            "dataset_sha256" => {
                if !is_hex64(val) { refuse("REFUSED_PROFILE: bad dataset_sha256"); }
                dsha = Some(val.to_string());
            }
            "baseline_sha256" => {
                if !is_hex64(val) { refuse("REFUSED_PROFILE: bad baseline_sha256"); }
                bsha = Some(val.to_string());
            }
            "candidate_sha256" => {
                if !is_hex64(val) { refuse("REFUSED_PROFILE: bad candidate_sha256"); }
                csha = Some(val.to_string());
            }
            _ => {}
        }
    }

    Profile {
        version: ver.unwrap_or_else(|| refuse("REFUSED_PROFILE: missing profile_version")),
        sha,
        k: k.unwrap_or_else(|| refuse("REFUSED_PROFILE: missing alphabet_size")),
        n: n.unwrap_or_else(|| refuse("REFUSED_PROFILE: missing n_events")),
        lb: lb.unwrap_or_else(|| refuse("REFUSED_PROFILE: missing l_b_bits")),
        lm: lm.unwrap_or_else(|| refuse("REFUSED_PROFILE: missing l_m_bits")),
        co: co.unwrap_or_else(|| refuse("REFUSED_PROFILE: missing co")),
        ro: ro.unwrap_or_else(|| refuse("REFUSED_PROFILE: missing ro")),
        eu: eu.unwrap_or_else(|| refuse("REFUSED_PROFILE: missing eu")),
        ei: ei.unwrap_or_else(|| refuse("REFUSED_PROFILE: missing ei")),
        em: em.unwrap_or_else(|| refuse("REFUSED_PROFILE: missing em")),
        anchor: anc.unwrap_or_else(|| refuse("REFUSED_PROFILE: missing temporal_anchor")),
        dsha: dsha.unwrap_or_else(|| refuse("REFUSED_PROFILE: missing dataset_sha256")),
        bsha: bsha.unwrap_or_else(|| refuse("REFUSED_PROFILE: missing baseline_sha256")),
        csha: csha.unwrap_or_else(|| refuse("REFUSED_PROFILE: missing candidate_sha256")),
    }
}

fn hash_file_stream(f: &mut File) -> (u64, [u8; 32]) {
    f.seek(SeekFrom::Start(0)).unwrap_or_else(|_| refuse("REFUSED_IO: seek failed"));
    let mut sh = Sha256::new();
    let mut buf = [0u8; 65536];
    let mut tot = 0u64;
    loop {
        let m = f.read(&mut buf).unwrap_or_else(|_| refuse("REFUSED_IO: read failed"));
        if m == 0 {
            break;
        }
        sh.update(&buf[..m]);
        tot += m as u64;
    }
    (tot, sh.finish())
}

fn load_dataset(path: &str, p: &Profile) -> (Vec<u16>, [u8; 32]) {
    let mut f = File::open(path).unwrap_or_else(|_| refuse("REFUSED_IO: cannot open dataset"));
    let (sz, dig) = hash_file_stream(&mut f);
    if hex_str(&dig) != p.dsha {
        refuse("REFUSED_HASH: dataset_sha256 mismatch");
    }
    if sz < 16 {
        refuse("REFUSED_FORMAT: dataset truncated");
    }
    f.seek(SeekFrom::Start(0)).unwrap();
    let mut hdr = [0u8; 16];
    f.read_exact(&mut hdr).unwrap_or_else(|_| refuse("REFUSED_IO: header read failed"));
    if &hdr[0..4] != b"TVD1" || u32::from_le_bytes(hdr[4..8].try_into().unwrap()) != 1 {
        refuse("REFUSED_FORMAT: bad TVD1 magic/version");
    }
    let hk = u32::from_le_bytes(hdr[8..12].try_into().unwrap()) as usize;
    let hn = u32::from_le_bytes(hdr[12..16].try_into().unwrap()) as usize;
    if hk != p.k || hn != p.n || sz != 16 + (hn as u64) * 2 {
        refuse("REFUSED_FORMAT: dataset dimension mismatch");
    }
    let mut body = vec![0u8; hn * 2];
    f.read_exact(&mut body).unwrap_or_else(|_| refuse("REFUSED_IO: body read failed"));
    let mut syms = Vec::with_capacity(hn);
    for chunk in body.chunks_exact(2) {
        let s = u16::from_le_bytes([chunk[0], chunk[1]]);
        if (s as usize) >= p.k {
            refuse("REFUSED_SYMBOL: symbol >= K");
        }
        syms.push(s);
    }
    (syms, dig)
}

#[derive(Copy, Clone, Eq, PartialEq)]
struct HeapItem {
    rem: u64,
    idx: usize,
}

impl Ord for HeapItem {
    fn cmp(&self, other: &Self) -> Ordering {
        self.rem.cmp(&other.rem).then_with(|| other.idx.cmp(&self.idx))
    }
}

impl PartialOrd for HeapItem {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

enum TvsStream {
    Uniform(usize),
    Q16(File, usize),
    Logits(File, usize),
}

impl TvsStream {
    fn open(path: &str, exp_hex: &str, k: usize, n: usize, hash_err: &str) -> (Self, [u8; 32]) {
        let mut f = File::open(path).unwrap_or_else(|_| refuse("REFUSED_IO: cannot open tvs"));
        let (sz, dig) = hash_file_stream(&mut f);
        if hex_str(&dig) != exp_hex {
            refuse(hash_err);
        }
        if sz < 20 {
            refuse("REFUSED_FORMAT: tvs truncated");
        }
        f.seek(SeekFrom::Start(0)).unwrap();
        let mut hdr = [0u8; 20];
        f.read_exact(&mut hdr).unwrap_or_else(|_| refuse("REFUSED_IO: tvs header failed"));
        if &hdr[0..4] != b"TVS1" || u32::from_le_bytes(hdr[4..8].try_into().unwrap()) != 1 {
            refuse("REFUSED_FORMAT: bad TVS1 magic/version");
        }
        let mode = u32::from_le_bytes(hdr[8..12].try_into().unwrap());
        let hk = u32::from_le_bytes(hdr[12..16].try_into().unwrap()) as usize;
        let hn = u32::from_le_bytes(hdr[16..20].try_into().unwrap()) as usize;
        if hk != k || hn != n {
            refuse("REFUSED_FORMAT: tvs dimension mismatch");
        }
        let st = match mode {
            0 => {
                if sz != 20 + (n as u64) * (k as u64) * 2 {
                    refuse("REFUSED_FORMAT: tvs Q16 length mismatch");
                }
                TvsStream::Q16(f, k)
            }
            1 => {
                if sz != 20 {
                    refuse("REFUSED_FORMAT: tvs UNIFORM length mismatch");
                }
                TvsStream::Uniform(k)
            }
            2 => {
                if sz != 20 + (n as u64) * (k as u64) * 4 {
                    refuse("REFUSED_FORMAT: tvs LOGITS length mismatch");
                }
                TvsStream::Logits(f, k)
            }
            _ => refuse("REFUSED_FORMAT: unknown tvs mode"),
        };
        (st, dig)
    }

    fn load_row(&mut self, t: usize, row: &mut [u16]) {
        match self {
            TvsStream::Uniform(k) => {
                let kk = *k as u64;
                let base = (Q_ONE / kk) as u16;
                let rem = (Q_ONE % kk) as usize;
                for (i, dst) in row.iter_mut().enumerate().take(*k) {
                    *dst = if i < rem { base + 1 } else { base };
                }
            }
            TvsStream::Q16(f, k) => {
                let kk = *k;
                let off = 20u64 + (t as u64) * (kk as u64) * 2;
                f.seek(SeekFrom::Start(off)).unwrap_or_else(|_| refuse("REFUSED_IO: tvs seek"));
                let mut raw = vec![0u8; kk * 2];
                f.read_exact(&mut raw).unwrap_or_else(|_| refuse("REFUSED_IO: tvs read"));
                let mut sum = 0u64;
                for i in 0..kk {
                    let v = u16::from_le_bytes([raw[i * 2], raw[i * 2 + 1]]);
                    if v == 0 {
                        refuse("REFUSED_ZERO_PROB: probability bin == 0");
                    }
                    row[i] = v;
                    sum += v as u64;
                }
                if sum != Q_ONE {
                    refuse("REFUSED_BAD_SUM: row Q16 sum != 65536");
                }
            }
            TvsStream::Logits(f, k) => {
                let kk = *k;
                let off = 20u64 + (t as u64) * (kk as u64) * 4;
                f.seek(SeekFrom::Start(off)).unwrap_or_else(|_| refuse("REFUSED_IO: tvs seek"));
                let mut raw = vec![0u8; kk * 4];
                f.read_exact(&mut raw).unwrap_or_else(|_| refuse("REFUSED_IO: tvs read"));
                let mut logits = Vec::with_capacity(kk);
                let mut lmax = i64::MIN;
                for i in 0..kk {
                    let lv = i32::from_le_bytes(raw[i * 4..i * 4 + 4].try_into().unwrap()) as i64;
                    if lv > lmax {
                        lmax = lv;
                    }
                    logits.push(lv);
                }
                let mut w = Vec::with_capacity(kk);
                let mut wsum = 0u64;
                for lv in logits {
                    let mut d = lv - lmax;
                    if d < -16000 {
                        d = -16000;
                    }
                    let nd = (-d) as u64;
                    let b2 = (nd * 1_442_695) / 1_000_000;
                    let sh = b2 / 1000;
                    let fr = b2 % 1000;
                    let x = (fr * 693_147) / 1000;
                    let t1 = x;
                    let t2 = (t1 * x) / 2_000_000;
                    let t3 = (t2 * x) / 3_000_000;
                    let t4 = (t3 * x) / 4_000_000;
                    let t5 = (t4 * x) / 5_000_000;
                    let es = (1_000_000 + t2 + t4) - (t1 + t3 + t5);
                    let mut wi = (es << 10) >> sh;
                    if wi < 1 {
                        wi = 1;
                    }
                    wsum += wi;
                    w.push(wi);
                }
                let remm = Q_ONE - (kk as u64);
                let mut qsum = 0u64;
                let mut heap = BinaryHeap::with_capacity(kk);
                for i in 0..kk {
                    let prod = remm * w[i];
                    let qi = 1 + (prod / wsum);
                    row[i] = qi as u16;
                    qsum += qi;
                    heap.push(HeapItem { rem: prod % wsum, idx: i });
                }
                let left = (Q_ONE - qsum) as usize;
                for _ in 0..left {
                    let top = heap.pop().unwrap();
                    row[top.idx] += 1;
                }
            }
        }
    }
}

fn neg_log2_q16_ub(q: u64) -> i64 {
    if q >= Q_ONE {
        return 0;
    }
    let mut k = 0u64;
    let mut t = q;
    while t >= 2 {
        t >>= 1;
        k += 1;
    }
    let mut x = q << (30 - k);
    let mut frac = 0u64;
    for _ in 0..24 {
        x = (x * x) >> 30;
        frac <<= 1;
        if x >= (1 << 31) {
            x >>= 1;
            frac |= 1;
        }
    }
    let log2_ub = k * 1_000_000 + ((frac * 1_000_000 + 8_388_608) >> 24);
    16_000_000 - (log2_ub as i64)
}

struct RangeEnc {
    low: u64,
    range: u64,
    cache: u64,
    have_cache: bool,
    pending: u64,
    out: Vec<u8>,
}

impl RangeEnc {
    fn new() -> Self {
        Self {
            low: 0,
            range: 0xFFFF_FFFF,
            cache: 0,
            have_cache: false,
            pending: 0,
            out: Vec::new(),
        }
    }

    fn shift_low(&mut self) {
        let c = self.low >> 32;
        let lo32 = self.low & 0xFFFF_FFFF;
        if lo32 < 0xFF00_0000 || c != 0 {
            if self.have_cache {
                self.out.push(((self.cache + c) & 0xFF) as u8);
            }
            while self.pending > 0 {
                self.out.push(((255 + c) & 0xFF) as u8);
                self.pending -= 1;
            }
            self.cache = (self.low >> 24) & 0xFF;
            self.have_cache = true;
        } else {
            self.pending += 1;
        }
        self.low = (self.low & 0x00FF_FFFF) << 8;
    }

    fn enc_row(&mut self, row: &[u16], k: usize, s: usize) {
        let mut cum = 0u64;
        for &v in row.iter().take(s) {
            cum += v as u64;
        }
        let r = self.range >> 16;
        self.low += r * cum;
        if s + 1 == k {
            self.range -= r * cum;
        } else {
            self.range = r * (row[s] as u64);
        }
        while self.range < RC_TOP {
            self.range <<= 8;
            self.shift_low();
        }
    }

    fn finish(mut self) -> Vec<u8> {
        for _ in 0..5 {
            self.shift_low();
        }
        self.out
    }
}

fn run_ideal_and_arith(st: &mut TvsStream, syms: &[u16], k: usize) -> (i64, i64, [u8; 32], bool) {
    let mut enc = RangeEnc::new();
    let mut row = vec![0u16; k];
    let mut id_sum = 0i64;
    for (t, &s) in syms.iter().enumerate() {
        st.load_row(t, &mut row);
        id_sum += neg_log2_q16_ub(row[s as usize] as u64);
        enc.enc_row(&row, k, s as usize);
    }
    let bs = enc.finish();
    let ar_bits = (bs.len() as i64) * 8;
    let mut sh = Sha256::new();
    sh.update(&bs);
    let dig = sh.finish();

    if bs.len() < 4 {
        return (id_sum, ar_bits, dig, false);
    }
    let mut code = ((bs[0] as u64) << 24) | ((bs[1] as u64) << 16) | ((bs[2] as u64) << 8) | (bs[3] as u64);
    let mut rg = 0xFFFF_FFFFu64;
    let mut pos = 4usize;
    for (t, &expected) in syms.iter().enumerate() {
        if code >= rg {
            return (id_sum, ar_bits, dig, false);
        }
        st.load_row(t, &mut row);
        let r = rg >> 16;
        let mut cum = 0u64;
        let mut s = 0usize;
        while s + 1 < k {
            let nx = cum + (row[s] as u64);
            if code < r * nx {
                break;
            }
            cum = nx;
            s += 1;
        }
        if s != expected as usize {
            return (id_sum, ar_bits, dig, false);
        }
        code -= r * cum;
        if s + 1 == k {
            rg -= r * cum;
        } else {
            rg = r * (row[s] as u64);
        }
        while rg < RC_TOP {
            if pos >= bs.len() {
                return (id_sum, ar_bits, dig, false);
            }
            code = ((code << 8) | (bs[pos] as u64)) & 0xFFFF_FFFF;
            pos += 1;
            rg <<= 8;
        }
    }
    let rt_ok = code == 0 && pos == bs.len();
    (id_sum, ar_bits, dig, rt_ok)
}

fn run_ans(st: &mut TvsStream, syms: &[u16], k: usize) -> (i64, [u8; 32], bool) {
    let mut row = vec![0u16; k];
    let mut x = RANS_L;
    let mut rev = Vec::new();
    for t in (0..syms.len()).rev() {
        st.load_row(t, &mut row);
        let s = syms[t] as usize;
        let mut c = 0u64;
        for &v in row.iter().take(s) {
            c += v as u64;
        }
        let f = row[s] as u64;
        let xmax = 32_768 * f;
        while x >= xmax {
            rev.push((x & 0xFF) as u8);
            x >>= 8;
        }
        x = ((x / f) << 16) + (x % f) + c;
    }
    let mut bs = Vec::with_capacity(4 + rev.len());
    bs.extend_from_slice(&(x as u32).to_le_bytes());
    for &b in rev.iter().rev() {
        bs.push(b);
    }
    let an_bits = (bs.len() as i64) * 8;
    let mut sh = Sha256::new();
    sh.update(&bs);
    let dig = sh.finish();

    if bs.len() < 4 {
        return (an_bits, dig, false);
    }
    let mut xd = u32::from_le_bytes(bs[0..4].try_into().unwrap()) as u64;
    if !(RANS_L..RANS_MAX).contains(&xd) {
        return (an_bits, dig, false);
    }
    let mut pos = 4usize;
    for (t, &expected) in syms.iter().enumerate() {
        st.load_row(t, &mut row);
        let m = xd & 0xFFFF;
        let mut cum = 0u64;
        let mut s = 0usize;
        while s + 1 < k {
            let v = row[s] as u64;
            if m < cum + v {
                break;
            }
            cum += v;
            s += 1;
        }
        if s != expected as usize {
            return (an_bits, dig, false);
        }
        let f = row[s] as u64;
        xd = f * (xd >> 16) + m - cum;
        while xd < RANS_L {
            if pos >= bs.len() {
                return (an_bits, dig, false);
            }
            xd = (xd << 8) | (bs[pos] as u64);
            pos += 1;
        }
    }
    let rt_ok = xd == RANS_L && pos == bs.len();
    (an_bits, dig, rt_ok)
}

fn env_ok(real_bits: i64, ideal_ub: i64, env_ub: i64) -> bool {
    (real_bits * 1_000_000 - ideal_ub).abs() <= env_ub
}

fn scale_div_i64(val: i64, scale: u64, den: u64) -> i64 {
    let negf = val < 0;
    let av = if negf { (-val) as u128 } else { val as u128 };
    let q = ((av * (scale as u128)) / (den as u128)) as u64;
    if negf { -(q as i64) } else { q as i64 }
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() != 5 {
        eprintln!("usage: turing-verify <profile.tsv> <sealed_data.bin> <baseline.tvs> <candidate.tvs>");
        process::exit(2);
    }
    let p = parse_profile(&args[1]);
    let (syms, ddig) = load_dataset(&args[2], &p);
    let (mut sb, bdig) = TvsStream::open(&args[3], &p.bsha, p.k, p.n, "REFUSED_HASH: baseline_sha256 mismatch");
    let (mut sc, cdig) = TvsStream::open(&args[4], &p.csha, p.k, p.n, "REFUSED_HASH: candidate_sha256 mismatch");

    let (id_b, ar_b, _am_b, rt_ar_b) = run_ideal_and_arith(&mut sb, &syms, p.k);
    let (an_b, _nm_b, rt_an_b) = run_ans(&mut sb, &syms, p.k);
    let (id_c, ar_c, am_c, rt_ar_c) = run_ideal_and_arith(&mut sc, &syms, p.k);
    let (an_c, nm_c, rt_an_c) = run_ans(&mut sc, &syms, p.k);

    let rt_ar = rt_ar_b && rt_ar_c;
    let rt_an = rt_an_b && rt_an_c;
    let env_bits = p.co + (p.ro * (p.n as i64)) / 1_000_000;
    let env_ub = env_bits * 1_000_000;
    let h1_ok = rt_ar
        && rt_an
        && env_ok(ar_b, id_b, env_ub)
        && env_ok(ar_c, id_c, env_ub)
        && env_ok(an_b, id_b, env_ub)
        && env_ok(an_c, id_c, env_ub);

    let t_id = (p.lb * 1_000_000 + id_b) - (p.lm * 1_000_000 + id_c);
    let t_sp = t_id / (p.n as i64);
    let t_ar = (p.lb + ar_b) - (p.lm + ar_c);
    let t_an = (p.lb + an_b) - (p.lm + an_c);

    let (es, yj) = if p.eu == 0 {
        ("NOT_MEASURED", "NONE".to_string())
    } else if p.ei > p.em {
        ("REJECTED_UNATTRIBUTABLE", "NONE".to_string())
    } else if h1_ok {
        ("ATTRIBUTED", scale_div_i64(t_an, 1_000_000_000, p.eu).to_string())
    } else {
        ("ATTRIBUTED", "NONE".to_string())
    };

    let pf = |b: bool| if b { "PASS" } else { "FAIL" };
    let body = format!(
        "profile_version={}\nprofile_sha256={}\ndataset_sha256={}\nbaseline_sha256={}\ncandidate_sha256={}\n\
         n_events={}\nalphabet_size={}\nL_B_bits={}\nL_M_bits={}\nL_ideal_B_ub={}\nL_ideal_M_ub={}\n\
         T_ideal_ub={}\nT_specific_ub={}\nL_arith_B_bits={}\nL_arith_M_bits={}\nT_arith={}\n\
         arith_M_sha256={}\nroundtrip_arith={}\nL_ans_B_bits={}\nL_ans_M_bits={}\nT_ans={}\n\
         ans_M_sha256={}\nroundtrip_ans={}\nH1_BRIDGE={}\ntemporal_anchor={}\nenergy_status={}\n\
         Y_eval_milli_TJ={}\nverdict={}\n",
        p.version,
        hex_str(&p.sha),
        hex_str(&ddig),
        hex_str(&bdig),
        hex_str(&cdig),
        p.n,
        p.k,
        p.lb,
        p.lm,
        id_b,
        id_c,
        t_id,
        t_sp,
        ar_b,
        ar_c,
        t_ar,
        hex_str(&am_c),
        pf(rt_ar),
        an_b,
        an_c,
        t_an,
        hex_str(&nm_c),
        pf(rt_an),
        pf(h1_ok),
        p.anchor,
        es,
        yj,
        pf(h1_ok),
    );
    let mut rsh = Sha256::new();
    rsh.update(body.as_bytes());
    let rdig = rsh.finish();
    print!("{}receipt_sha256={}\n", body, hex_str(&rdig));
    process::exit(if h1_ok { 0 } else { 1 });
}
