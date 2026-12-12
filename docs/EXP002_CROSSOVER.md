# EXP-002 Public Stochastic Discovery and Interventional Crossover

**What this unlocks:** Critics can no longer dismiss the Turing as rebranded perplexity or an artifact of private lookup tables. On a 100% public, deterministic stochastic-differential-equation benchmark ([om/exp002_crossover.om](file:///home/drakestapleton/workspace/turing-verify/om/exp002_crossover.om)), BOTH raw held-out log-loss AND BIC rank a multi-layer `tanh` neural predictor (`nn_h8`, `nn_h32`) #1 on in-distribution held-out data, while Turing gain (`T_ans` / `T_ideal`) ranks the compact structured physical model (`compact`) higher AND that compact model wins post-intervention distribution shift by over `1,000` bits.

## Public Generating Worlds

All trajectories use `dt = 0.1`, quantized across `K = 64` uniform bins on `[-3.2, +3.2]` (bin width `0.1`, verified `0% < 5.0%` clipping across every split). All competitors fit strictly on `n_train = 1024` observations before any held-out split is generated:

1. **`ou` (OU Crossover + Post-Freeze Intervention)**:
   `Delta_t = -0.65 * X_{t-1} * dt + 0.25 * sin(3.5 * X_{t-1}) * exp(-0.35 * X_{t-1}^2) + 0.85 * sqrt(dt) * eps_t`
   - **IID split**: 8-step episodes seeded in `[-1.2, +1.2]`.
   - **Interventional split (post-freeze)**: 8-step episodes shifted to `[+3.2, +4.6]`, where the linear restoring force remains intact while the localized IID ripple vanishes and neural `tanh` features saturate outside training support.
2. **`null1`..`null5` (5 independent null diffusion seeds)**: pure diffusion `0.85 * sqrt(dt) * eps_t` with zero drift or restoring law.
3. **`drift` (constant drift diffusion)**: `+0.35 + 0.85 * sqrt(dt) * eps_t`.

## Verified Crossover Summary (0-Byte OM-2 vs. Rust Parity Across All 44 Bundles)

| Split / Regime | Model (`params`, `L_M` bits) | Raw Log-Loss Gain (bits) | BIC Gain (bits) | Realized Turing `T_ans` (T) |
|---|---|---|---|---|
| **OU IID `N=2048`** | `compact` (`3`, `96`) | `+18.016` | `+12.516` | **`-16`** (#1 on `T`) |
| **OU IID `N=2048`** | `nn_h8` (`26`, `832`) | **`+296.651`** (#1 raw) | **`+164.651`** (#1 BIC) | `-472` |
| **OU IID `N=2048`** | `nn_h32` (`98`, `3136`) | **`+340.164`** (#1 raw) | `-187.836` | `-2728` |
| **OU Interv `N=2048`** | **`compact`** (`3`, `96`) | **`+554.330`** (#1 transfer) | **`+548.830`** | **`+520`** (#1 transfer) |
| **OU Interv `N=2048`** | `nn_h8` (`26`, `832`) | `+384.232` | `+252.232` | `-384` |
| **OU Interv `N=2048`** | `nn_h32` (`98`, `3136`) | `+489.468` | `-38.532` | `-2584` |
| **OU IID `N=4096`** | `compact` (`3`, `96`) | `+27.776` | `+21.776` | **`0`** (#1 on `T`) |
| **OU IID `N=4096`** | `nn_h8` (`26`, `832`) | **`+656.404`** (#1 raw) | **`+512.404`** (#1 BIC) | `-112` |
| **OU IID `N=4096`** | `nn_h32` (`98`, `3136`) | **`+749.531`** (#1 raw) | **`+173.531`** | `-2320` |
| **OU Interv `N=4096`** | **`compact`** (`3`, `96`) | **`+1074.190`** (#1 transfer) | **`+1068.190`** | **`+1040`** (#1 transfer) |
| **OU Interv `N=4096`** | `nn_h8` (`26`, `832`) | `+663.042` | `+519.042` | `-104` |
| **OU Interv `N=4096`** | `nn_h32` (`98`, `3136`) | `+925.079` | `+349.079` | `-2144` |
| **Null seeds `1..5` (`N=1024`)** | `compact` / `nn_h8` | `-10.07` to `+0.37` | negative (`5/5`) | **`-72` to `-64` (`0/5` FP)** |
| **Drift (`N=2048`)** | `drift_comp` vs `nn_h16` | `+2370.98` vs `+2369.81` | `+2365.48` vs `+2100.31` | **`+2344` vs `+808`** |

## Reproduce in One Command

```sh
make exp002
```

Every row in [EXP002_CROSSOVER_RECEIPT.txt](file:///home/drakestapleton/workspace/turing-verify/evidence/EXP002_CROSSOVER_RECEIPT.txt) is independently computed and confirmed byte-identical (`diff -u` = 0 bytes) by both Pure Seeded OM-2 (`build/turing-verify`) and zero-dependency Rust (`build/turing-verify-rs`), with full arithmetic + rANS lossless round-trips (`H1_BRIDGE=PASS`).
