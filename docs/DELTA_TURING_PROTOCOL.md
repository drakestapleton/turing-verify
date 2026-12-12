# Base-as-Baseline Delta-Turings and Live drand Temporal Sealing

## What This Unlocks

Evaluating fine-tunes, LoRA adapters, and RL runs with raw Turing accounting hits two walls: web-scale pretraining overlap audits are intractable, and charging the full base model crushes every downstream improvement below zero. Temporal sealing with a live external randomness beacon solves the contamination problem without inspecting historical corpora, because any post-freeze evaluation stream is generated strictly after the checkpoint cryptographic commit. Declaring the frozen base checkpoint as both shared background `G` and baseline `B` sets `L(B|G) = 0`, so candidate `M` pays only the exact coded diff bits `L(M|G)` plus residual ANS entropy coding over the post-freeze token stream.

## Protocol Specification

1. **Pre-freeze checkpoint commit (`./build/delta-turing-exp freeze`)**:
   - Capture current `drand` quicknet round `R_pre` before or alongside freeze.
   - Freeze base checkpoint `build/delta/base_G.bin` (`40,000` bytes = `320,000` bits), compact domain adapter `build/delta/adapter_compact.bin` (`72` bytes = `576` bits coded class-transition diff), and overparameterized adapter `build/delta/adapter_bloated.bin` (`32,000` bytes = `256,000` bits).
   - Record SHA-256 digests in `build/delta/pre_freeze_commit.txt`.
2. **Causal future sealing (`api.drand.sh` quicknet chain)**:
   - Poll `drand` until a strictly newer beacon round `R_post > R_pre` arrives (`POST_ROUND > PRE_ROUND`).
   - Re-hash frozen checkpoint binaries and assert zero post-freeze mutation.
   - Generate sealed post-freeze `D_domain` (`N=2048, K=256`) and unstructured uniform `D_null` (`N=1024, K=256`) seeded deterministically from `R_post` randomness.
3. **Base-as-Baseline Delta-Turing accounting**:
   - Set `L(B|G) = 0` with `B = G` logits (`mode=2`) for Delta runs (`delta_compact`, `delta_bloated`, `delta_null`).
   - Charge `M` its exact binary diff cost `L(M|G)` (`576` bits compact, `256,000` bits bloated).
   - Contrast directly against `full_base_wall`, which runs the identical compact predictions against uniform baseline `B` while charging the full `320,576`-bit base plus adapter cost.

## Verified Live Run Results (`drand` Quicknet Round `34761538` -> `34761539`)

- Pre-freeze `drand` round: `34761538` (`randomness=7e048542aa6a98ef9bcda60a02afdbcde59189a9f5bbc758b59c59dc652b21e2`)
- Post-freeze `drand` round: `34761539` (`randomness=78ac7641fbd7274926c5adbfde9979a3f9cd4c753cd1212c4bbabb16be13e165`)
- Verifier parity: `0`-byte `diff -u` between Pure OM-2 `./build/turing-verify` and independent Rust `./build/turing-verify-rs` on all 4 bundles, with `H1_BRIDGE=PASS`.

| Bundle | Events `N` | Baseline `B` | `L(B\|G)` bits | `L(M\|G)` bits | `L_ans(D\|B)` bits | `L_ans(D\|M)` bits | `T_ans` bits | Gate Status |
| :--- | ---: | :--- | ---: | ---: | ---: | ---: | ---: | :--- |
| `delta_compact` | 2048 | Frozen base `G` | 0 | 576 | 14952 | 10936 | +3440 | `PASS (> 1000)` |
| `delta_bloated` | 2048 | Frozen base `G` | 0 | 256000 | 14952 | 10896 | -251944 | `PASS (< 0)` |
| `delta_null` | 1024 | Frozen base `G` | 0 | 576 | 8368 | 9096 | -1304 | `PASS (<= 0)` |
| `full_base_wall` | 2048 | Uniform (`mode=1`) | 0 | 320576 | 16416 | 10936 | -315096 | `PASS (< -200000)` |

## Interpretation

- `delta_compact` unlocks clean positive net Delta-Turings (`+3440`) on live post-freeze causal data without corpus overlap auditing.
- `delta_bloated` achieves slightly tighter raw token codelength (`10896` vs `10936` bits) yet loses decisively (`-251944`) once its `256,000`-bit diff budget is billed.
- `delta_null` rejects structure adaptation on unstructured post-freeze bytes (`-1304`).
- `full_base_wall` confirms why naive full-checkpoint billing breaks (`-315096`) on identical compact predictions.
- Evidence receipt: [DELTA_TURING_RECEIPT.txt](../evidence/DELTA_TURING_RECEIPT.txt), signed and tamper-tested via Ed25519.
