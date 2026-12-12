# turing-verify: Zero-Trust Independent Verifier and Version 3 Protocol Suite

## What This Unlocks

`turing-verify` removes self-grading from Turing compression accounting and delivers all five empirical pillars requested for Version 3 of *Computing Machinery and Understanding: The Turing* (Zenodo `23548298`):

1. **Zero-trust standalone dual verification (Track 4)**: Two independent binaries compiled from different languages (`om/turing_verify.om` in Pure Seeded OM-2 and `rs/turing_verify_rs.rs` in zero-dependency Rust) take `(profile.tsv, sealed_data.bin, baseline.tvs, candidate.tvs)` and verify exact `T_ideal`, bit-exact arithmetic and rANS codelengths (`H1_BRIDGE`), SHA-256 bindings, hostile distribution integrity, energy attribution tolerance, and Ed25519 receipt signatures with `0`-byte cross-implementation diff.
2. **EXP-002 public interventional crossover (Track 1)**: Separates raw held-out log-loss and BIC from Turing (`T_ans`) on public stationary and shifted Ornstein-Uhlenbeck trajectories (`om/exp002_crossover.om`), proving where overparameterized predictors win IID log-loss/BIC (`+656.40` / `+749.53` vs `+27.78` raw) while `T_ans` selects the compact true causal law (`0 > -112 / -2320`) that wins post-intervention transfer (`+1040` vs `-104 / -2144`).
3. **Live `drand` Base-as-Baseline Delta-Turings (Track 2)**: Eliminates historical pretraining overlap audits and the base-checkpoint parameter wall by committing frozen checkpoints pre-round (`PRE_ROUND = 34761538`), waiting for a strictly newer live `drand` beacon (`POST_ROUND = 34761539`), and setting `L(B|G) = 0`. A compact `576`-bit class-transition adapter earns `+3440` Delta-Turings, while a `256,000`-bit bloated adapter loses (`-251944`), a null stream is rejected (`-1304`), and full-base billing is exposed side by side (`-315096`).
4. **`CEXP-1` locked specification and 30x12 empirical benchmark (Track 5)**: Settles all four open Section 8 parameters (`4.0x` calibration ceiling, clean/unclean abort rules, non-amortized full library cost ledger, node/param/selection bit costs) and runs `30` paired `12`-task sequences (`574,560` scored observations) in `om/cexp1_bench.om` across `lib_free`, `lib_retain`, and `neural_preq` with matched `20,000`-eval budgets.
5. **Isolated wall-boundary metering and physical H5 yield contrast (Track 3)**: Enforces physical single-tenant isolation with a hard `|I_AB| / E_AB > 5%` rejection gate (`REJECTED_UNATTRIBUTABLE`), comparing Pure OM-2 native execution (`om/h5_eval_om.om`) against an unoptimized dynamic Rust pipeline (`rs/h5_eval_baseline_rs.rs`) at byte-exact equal `T_ans = 3928` bits to demonstrate an `81.20x` yield contrast (`13,023.829` vs `160.393 T/J`) strictly outside the live wall-UPS uncertainty envelope.

## Summary of Verified Version 3 Results

| Track | Command | Headline Verified Output | Cross-Verifier Parity | Evidence |
| :--- | :--- | :--- | :--- | :--- |
| Track 4 | `make verify` | 5 parity pass, 3 hostile refused (`rc=2`), Ed25519 PASS | `0`-byte diff | [TURING_VERIFY_PARITY_RECEIPT.txt](evidence/TURING_VERIFY_PARITY_RECEIPT.txt) |
| Track 1 | `make exp002` | 8 crossover regimes, 0/5 null false pos, drift pass | 44/44 `0`-byte diff | [EXP002_CROSSOVER.md](docs/EXP002_CROSSOVER.md) |
| Track 2 | `make delta-turing` | Compact `+3440`, bloated `-251944`, null `-1304`, wall `-315096` | 4/4 `0`-byte diff | [DELTA_TURING_PROTOCOL.md](docs/DELTA_TURING_PROTOCOL.md) |
| Track 5 | `make cexp1` | `lib_retain - neural_preq = +10,991.98 T/seq`; `lib_retain - lib_free = -2.09` (straddles zero) | 9/9 `seq0` `0`-byte diff | [CEXP1_PROFILE_V1.md](docs/CEXP1_PROFILE_V1.md) |
| Track 3 | `make h5-energy` | Equal `T_ans = 3928`; `81.20x` yield separation; contended refused | 3/3 `0`-byte diff | [H5_ENERGY_PROTOCOL.md](docs/H5_ENERGY_PROTOCOL.md) |

## Quick Verification

```sh
make verify
make exp002
make delta-turing
make cexp1
make h5-energy
sha256sum -c evidence/SHA256SUMS.txt
```

- Single-command zero-dependency CLI interface: `./build/turing-verify <profile.tsv> <sealed_data.bin> <baseline.tvs> <candidate.tvs>`
- Split-custody OIDC Cosign workflow: [turing-verify-ci.yml](.github/workflows/turing-verify-ci.yml)
- Ed25519 receipt signing & verification helper: [sign_receipt.sh](scripts/sign_receipt.sh)

## Licensing

Canonical first-party license: `Apache-2.0 WITH LLVM-exception` ([LICENSE](LICENSE)) plus [NOTICE](NOTICE).
