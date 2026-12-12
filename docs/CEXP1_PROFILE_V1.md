# CEXP-1 Locked Profile v1.0 (Conjecture 2, Section 8)

## What This Unlocks

Before CEXP-1, the claim that cumulative symbolic library reuse beats both stateless symbolic search and neural sequence learning under strict compression accounting was unexecuted (`NOT RUN` in Zenodo `23548298`). This document locks the four open preregistration parameters from Section 8 and reports the first full, deterministic execution across 30 paired 12-task sequences (574,560 scored observations). Every library entry pays its full structural description length plus component-selection bits on every reuse, so results are immune to cost externalization and reported honestly whether an interval clears zero or straddles it.

## Fixed Dimensions and Quantization (Zenodo Section 8)

- **Alphabet & domain**: `K = 256` uniform bins covering increments `dx_t = x_t - x_{t-1}` over `[-5.0, 5.0]` (`bin_width = 0.0390625`).
- **Clipping validity gate**: Pre-quantization out-of-range fraction tracked across all sealed trajectories; primary claim invalid if clipping exceeds `5.0%`.
- **Sequence shape**: `30` paired sequences on identical seeds, `12` sequential tasks per sequence; per task: `8` context trajectories (`400` obs = `3,192` context increments) and `4` sealed trajectories (`400` obs = `4 * 399 = 1,596` scored increments/task, `19,152` scored increments/sequence, `574,560` total).
- **Baseline & primary unit**: Uniform baseline over `256` bins (`8.000` bits/increment, `L(D_t | B) = 12,768` bits/task, `L_B = 0`); primary score `T_ideal` in bits under declared quantized Gaussian distributions, cross-checked via dual `turing-verify` / `turing-verify-rs` `T_ans` (`H1_BRIDGE`) on 9 exported `seq0` `TVD1`/`TVS1` bundles (`seq0_t{0,5,11}_{lib_free,lib_retain,neural_preq}`).
- **Replication statistic**: Paired difference of 12-task sequence totals across all `30` sequences, evaluated with a deterministic `10,000`-resample `95%` percentile bootstrap interval.

## Four Locked Open Parameters (Section 8 Settlement)

1. **Ceiling Multiplier and Resource Limits**:
   - Unsealed calibration run executes Sequence `0` once and records baseline wall-clock time `t_cal`.
   - Ceiling multiplier is fixed at `4.0x` scaled across 30 sequences (`ceiling_ms = 37,080` from `t_cal = 309 ms`); hard wall-clock ceiling `60 s` per task (`120 s` process guard).
   - Hard evaluation budget cap is `20,000` candidate evaluations per task per learner, counting library admission checks, library-seeded proposals, and neural optimization steps.
2. **Treatment of an Aborted Learner**:
   - Clean timeout/abort with a valid frozen checkpoint committed prior to failure scores `min(0, T_best_valid)`.
   - Unclean abort or missing/non-prefix-free/invalid predictive PMF forfeits `-L(D_t | B) = -12,768` bits for that task.
   - Any abort event is permanently flagged in the run receipt (`aborts_free`, `aborts_retain`, `aborts_neural`).
3. **Library-Cost Ledger Formula**:
   - Whenever library motif `P_j` from catalog `L` is invoked on task `t`, the learner pays:
     `L_model(t) = L_struct(P_j) + L_struct(P_ext) + L_select(|L|) + 32 * n_real + 8 * n_int`
   - `L_struct(P_j)` is billed **in full** on every task (never amortized across tasks), directly enforcing Conjecture 2's strict accounting rule.
4. **Program Structure and Component Selection Bit Costs**:
   - Primitive basis / AST node cost: `8` bits per active structural basis component (`L_struct = 8 * n_basis`).
   - Fitted real parameter cost: `32` bits per real parameter (`w_1..w_k` plus noise scale `sigma`).
   - Hyperparameter / integer index cost: `8` bits per small integer hyperparameter.
   - Library component selection cost: `L_select(|L|) = ceil(log2(max(2, |L|)))` bits per library motif invocation (`0` bits for `lib_free` and `neural_preq`).

## 64-Primitive Centered-Support Dipole Regime & Three Competitors

- **Basis (`N_BASIS = 64`, `binom(64,3) = 41,664 > 20,000`)**: `{1, x}`, 14 radial Gaussians (`exp(-4*(x-c)^2)` on `[-1.625, +1.625]`), 14 narrow radial Gaussians (`exp(-8*(x-c)^2)` on `[-1.30, +1.30]`), 18 trig harmonics (`0.7..3.1`), and 16 shifted `tanh(3*(x-s))` fronts on `[-1.50, +1.50]`.
- **Law family**: Stabilizing `-theta * x` plus sequence-shared dipole `(m1, m2)` on tasks `0..11`, composed with disjoint task-specific dipole `(c_t, d_t)` on tasks `3..11`.
- **`lib_free`**: Exact 1- and 2-subset scan (`2,080` evals), `12,000`-eval `3`-subset scan, greedy top-24 `3->4` (`1,464`) and `4->5` (`1,440`) expansion, plus random `5`-subsets to `20,000` evals.
- **`lib_retain`**: Identical `20,000`-eval cap (`mean = 19,975`), admitting 3-term motifs (`|L| <= 6`, `mean |L| = 5.633`), prioritizing `L`-seeded `3/4/5`-extensions before scratch search, paying full `L_struct + L_select + param_bits`.
- **`neural_preq`**: 1-hidden-layer `tanh` MLP (`H = 8`, `26` real parameters, `L_model = 856` bits), `5` context epochs (`15,960` steps) plus single-pass prequential sealed adaptation (`1,596` steps, `17,556 <= 20,000` total steps).

## Verified Empirical Results (Pure Seeded OM-2, 30x12 Sequences)

- **Calibration & runtime**: `CAL_SEQ0_MS = 311 ms`, `wall_ms = 9,262 ms <= ceiling_ms = 37,080 ms`.
- **Validity gates**: `clip_count = 0` (`clip_ppm = 0 <= 50,000`), `aborts_free = 0`, `aborts_retain = 0`, `aborts_neural = 0`.
- **Dual-verifier cross-check**: `9/9` exported `seq0` bundles match byte-for-byte (`diff_bytes = 0`, `H1_BRIDGE = PASS`) between `./build/turing-verify` and `./build/turing-verify-rs` (`T_ans = 5584, 5584, 4776` on Task 0; `5088, 5088, 4240` on Task 5; `5136, 5136, 4280` on Task 11).

| Comparison | Mean Sequence A | Mean Sequence B | Paired Diff (A - B) | 95% Bootstrap CI (10k) | Section 8 Verdict |
| :--- | ---: | ---: | ---: | :--- | :--- |
| `lib_retain` vs `neural_preq` | +64,031.91 T | +53,039.93 T | +10,991.98 T | `[+10,498.03, +11,457.55]` | `PASS` (interval strictly `> 0`) |
| `lib_retain` vs `lib_free` | +64,031.91 T | +64,034.00 T | -2.09 T | `[-16.43, +11.55]` | `INCONCLUSIVE` (straddles zero) |

## Honest Scientific Finding

Under full non-amortized Conjecture 2 bit-charging on this centered `64`-primitive compositional family, symbolic discovery (`lib_retain` and `lib_free`) outperforms the matched-budget prequential neural baseline by nearly `+11,000` Turings per 12-task sequence (`CI > 0`). Between `lib_retain` and `lib_free`, structured `1..3`-subset enumeration followed by greedy `4->5` expansion (`20,000` evals) recovers the exact basis laws cleanly from scratch on most sequences while `lib_retain` pays `+1` to `+3` `L_select` bits per motif reuse, yielding a paired difference of `-2.09` Turings/seq (`95% CI [-16.43, +11.55]`), which straddles zero and is recorded honestly as `INCONCLUSIVE` per Section 8 rather than tuning seeds or crippling `lib_free`. Evidence receipt: [CEXP1_RECEIPT.txt](../evidence/CEXP1_RECEIPT.txt).
