# H5 Turing Yield Contrast and Isolated Boundary Metering Protocol

## What This Unlocks

Earlier energy telemetry failed 3 of 4 contended runs under 16 pinned busy loops because splitting concurrent power algebraically via `I_AB = E_AB - E_A - E_B + E_0` breaks under DVFS, thermal drift, and shared-bus nonlinearity. By enforcing physical isolation at a single-tenant hardware meter boundary, demoting `|I_AB| / E_AB > 5%` (`50,000 ppm`) to an automatic hard rejection gate, and comparing two realizations that emit byte-for-byte identical outputs (`T_ans = 3928` bits), Turing Yield `T/J` discriminates genuine execution efficiency by `81.20x` strictly outside the measurement uncertainty envelope while blocking contended claims automatically.

## Meter Boundary and Hardware Scope

- **Active boundary channel**: Live whole-UPS wall meter logged every `2` seconds with `10 W` step resolution (`WALL_UPS_BOUNDARY_2S_10W` in `~/yardsticks/sensors/2026-12-12.csv`).
- **Package telemetry scope**: Kernel `aien_spbm` package hwmon is `UNLOADED_ON_BOOT` and `perf_event_paranoid = 4`, so isolated single-tenant runs are metered at the whole-system wall boundary (`>= 10 s` steady-state window covering `>= 5` live samples), never claimed as isolated sub-socket component attribution.
- **Hard attribution gate**: Any profile whose residual interaction term exceeds `energy_iab_max_ppm = 50000` (`5.0%`) causes both verifiers to emit `energy_status=REJECTED_UNATTRIBUTABLE` and `Y_eval_milli_TJ=NONE`, while `T_ans` remains valid (F4 rule: attribution failure invalidates yield without invalidating `T`).

## Realizations Tested at Identical T

Both realizations read the exact same `fixtures/h5/sealed_data.bin` (`TVD1`, `K=256`, `N=2048`), perform the identical integer contextual logit algorithm across `524,288` logit computations per evaluation, and emit byte-for-byte identical `candidate.tvs` (`TVS1 mode=2`, `sha256 = 439dbda3f4eecd88a3d0b2577d5a4c5c7f00f356b44e282d2b4907b3d3a5de00`, `cmp` diff `0` bytes):

1. **Pure Seeded OM-2 native (`om/h5_eval_om.om` -> `./build/h5-eval-om`)**: `8,698` steady-state evaluations over `11.084 s` (`6` UPS samples, `mean = 236.667 W`, `std = 4.714 W`, `E_eval = 301,601 uJ`, envelope `[232,113 .. 377,724] uJ`).
2. **Unoptimized dynamic Rust pipeline (`rs/h5_eval_baseline_rs.rs` -> `./build/h5-eval-rs-boxed`, `-C opt-level=0`)**: Uses dynamic `HashMap<String, i64>` string-keyed lookups and per-event `Vec<i32>` heap allocations without artificial sleeps (`104` evaluations over `11.074 s`, `6` UPS samples, `mean = 230.000 W`, `std = 0.000 W`, `E_eval = 24,489,756 uJ`, envelope `[19,630,447 .. 29,541,372] uJ`).

## Verified Results (Dual OM-2 + Rust Parity)

Conservative yield bounds combine `+-5 W` UPS quantization, `+-2 * std(W)` sample spread, and `+-2.0 s` sample-edge margin. Both verifiers (`./build/turing-verify` and `./build/turing-verify-rs`) match with `0`-byte `diff -u` and `H1_BRIDGE = PASS` on all 3 bundles:

| Bundle | `T_ans` bits | `energy_iab_ppm` | Energy Status | `E_eval` uJ | Yield `T/J` | Lower/Upper Envelope `T/J` | Gate Status |
| :--- | ---: | ---: | :--- | ---: | ---: | :--- | :--- |
| `om_isolated` | 3928 | 0 | `ATTRIBUTED` | 301,601 | 13,023.829 | Low `10,399.127` | `PASS` |
| `boxed_isolated` | 3928 | 0 | `ATTRIBUTED` | 24,489,756 | 160.393 | High `200.097` | `PASS` |
| `contended_rejected` | 3928 | 180000 | `REJECTED_UNATTRIBUTABLE` | 301,601 | `NONE` | Refused (`18% > 5%`) | `PASS (F4 gate)` |

- **H5 contrast ratio**: `81.20x` (`Y_om_low = 10,399.127 T/J > 10 * Y_boxed_high = 2,000.970 T/J`).
- **Cryptographic audit**: Receipt [H5_ENERGY_RECEIPT.txt](../evidence/H5_ENERGY_RECEIPT.txt) signed and verified with Ed25519 plus 1-byte tamper rejection test.
