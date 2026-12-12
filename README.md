# turing-verify

**What this unlocks:** Any engineer or researcher can pull `turing-verify`, score a baseline and candidate on public sealed data or post-freeze logit streams in under five minutes, verify exact bit-level lossless decompression under two independent implementations (Pure Seeded OM-2 and zero-dependency Rust), and generate a cryptographically checkable receipt with zero trust required in the author's environment.

## Dual-Implementation Verification Matrix

| Component | Language | Purpose | Path |
|---|---|---|---|
| **Primary Verifier** | Pure Seeded OM-2 (`seed/out/omc`) | Standalone ELF scorer (`T_ideal`, `T_arith`, `T_ans`, integer softmax, energy gate) | [om/turing_verify.om](om/turing_verify.om) |
| **Independent Second Verifier** | Zero-dependency Rust (`std` only) | Independent implementation producing byte-identical receipts and bitstreams | [rs/turing_verify_rs.rs](rs/turing_verify_rs.rs) |
| **Public Fixture Generator** | Pure Seeded OM-2 | Generates all 5 positive and 3 hostile test suites from zero | [om/gen_public_fixtures.om](om/gen_public_fixtures.om) |
| **Ed25519 Receipt Signer** | POSIX shell + OpenSSL 3 | Keygen, signing, and tamper-rejection verification | [scripts/sign_receipt.sh](scripts/sign_receipt.sh) |
| **Ephemeral CI Workflow** | GitHub Actions + Cosign | Split-custody verification and OIDC keyless artifact signing | [.github/workflows/turing-verify-ci.yml](.github/workflows/turing-verify-ci.yml) |

## Five-Minute Quickstart

```sh
make build
make verify
```

To score any `(profile.tsv, sealed_data.bin, baseline.tvs, candidate.tvs)` tuple manually:

```sh
./build/turing-verify    profile.tsv sealed_data.bin baseline.tvs candidate.tvs
./build/turing-verify-rs profile.tsv sealed_data.bin baseline.tvs candidate.tvs
```

## Canonical Binary Formats

1. **`sealed_data.bin` (`TVD1`)**: 16-byte little-endian header (`"TVD1"`, `version=1`, `K`, `N`), followed by `N` `u16` symbols (`0 <= s_t < K`).
2. **`baseline.tvs` / `candidate.tvs` (`TVS1`)**: 20-byte little-endian header (`"TVS1"`, `version=1`, `mode`, `K`, `N`):
   - `mode=0` (`Q16_ROW`): `N * K` `u16` probabilities (`q_i >= 1`, row sum `== 65536`).
   - `mode=1` (`Q16_UNIFORM`): 0 payload bytes (deterministic `65536 / K` + remainder split).
   - `mode=2` (`LOGITS_I32_MILLI`): `N * K` `i32` milli-logits (`round(logit * 1000)`), deterministically converted via pure-integer softmax to Q16 (`q_i >= 1`, row sum `== 65536`) with identical tie-breaking across OM-2 and Rust.
3. **`profile.tsv`**: `key=value` lines binding `profile_version`, `alphabet_size`, `n_events`, `l_b_bits`, `l_m_bits`, coder overhead bounds, energy metering (`energy_eval_uj`, `energy_iab_ppm`, `energy_iab_max_ppm`), `temporal_anchor` (e.g. `drand:<round>:<hex>`), and SHA-256 digests of data, baseline, and candidate.

## Security and Scientific Controls

- **Fail-closed hash and format validation**: mismatched SHA-256 digests, zero probability bins, or non-65536 Q16 sums refuse execution with non-zero exit code `2`.
- **Dual reference coders (`H1_BRIDGE`)**: 32-bit byte range coder (`T_arith`) and 32-bit rANS coder (`T_ans`) both execute full encode + decode lossless round-trip checks against `sealed_data.bin`.
- **Unattributed energy rejection gate**: whenever `energy_iab_ppm > energy_iab_max_ppm` (default `50000` ppm = 5%), `energy_status` locks to `REJECTED_UNATTRIBUTABLE` and `Y_eval_milli_TJ` emits `NONE`.
- **Honest scope**: verified dual-language parity receipt lives at [evidence/TURING_VERIFY_PARITY_RECEIPT.txt](evidence/TURING_VERIFY_PARITY_RECEIPT.txt). Sigstore/Cosign OIDC workflow is defined in CI config and `NOT_RUN` locally on this host without GitHub Actions OIDC runner credentials.
