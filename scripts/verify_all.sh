#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 Drake Stapleton (AIEN / aien-dev)
# End-to-end dual-language verification harness for turing-verify.

set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT_DIR"

OMC="${OMC:-/home/drakestapleton/omega-mv/seed/out/omc}"
INSPECTOR="${INSPECTOR:-/home/drakestapleton/.local/bin/omega-inspector}"
RUSTC="${RUSTC:-rustc}"

mkdir -p build evidence

echo "=== 1. BUILD PURE OM-2 & RUST VERIFIERS ==="
"$OMC" < om/turing_verify.om > build/turing-verify.tmp
chmod +x build/turing-verify.tmp
mv -f build/turing-verify.tmp build/turing-verify

"$OMC" < om/gen_public_fixtures.om > build/gen-public-fixtures.tmp
chmod +x build/gen-public-fixtures.tmp
mv -f build/gen-public-fixtures.tmp build/gen-public-fixtures

"$RUSTC" --edition 2021 -O -D warnings rs/turing_verify_rs.rs -o build/turing-verify-rs

if [ -x "$INSPECTOR" ]; then
    echo "=== 2. STATIC OM-2 HAZARD SCAN ==="
    "$INSPECTOR" scan om/turing_verify.om
    "$INSPECTOR" scan om/gen_public_fixtures.om
fi

echo "=== 3. GENERATE PUBLIC FIXTURES (PURE OM-2) ==="
./build/gen-public-fixtures

RECEIPT="evidence/TURING_VERIFY_PARITY_RECEIPT.txt"
: > "$RECEIPT.tmp"
{
    echo "receipt: TURING_VERIFY_DUAL_PARITY_V3"
    echo "commit: $(git rev-parse --short=12 HEAD 2>/dev/null || echo uncommitted)"
    echo "omc_sha256: $(sha256sum "$OMC" | awk '{print $1}')"
    echo "rustc_version: $($RUSTC --version)"
    echo "kind: development public-fixture parity run (Pure Seeded OM-2 vs zero-dependency Rust)"
} >> "$RECEIPT.tmp"

echo "=== 4. DUAL-VERIFIER BYTE-EXACT PARITY ==="
for suite in markov16 logits256 lemma2_memorizer energy_isolated energy_contended; do
    om_out="build/${suite}.om.out"
    rs_out="build/${suite}.rs.out"
    ./build/turing-verify "fixtures/${suite}/profile.tsv" "fixtures/${suite}/sealed_data.bin" "fixtures/${suite}/baseline.tvs" "fixtures/${suite}/candidate.tvs" > "$om_out"
    ./build/turing-verify-rs "fixtures/${suite}/profile.tsv" "fixtures/${suite}/sealed_data.bin" "fixtures/${suite}/baseline.tvs" "fixtures/${suite}/candidate.tvs" > "$rs_out"
    diff -u "$om_out" "$rs_out"
    grep -q '^H1_BRIDGE=PASS$' "$om_out"
    grep -q '^verdict=PASS$' "$om_out"
    if [ "$suite" = "lemma2_memorizer" ]; then
        t_an=$(sed -n 's/^T_ans=//p' "$om_out")
        [ "$t_an" -le -499000 ] || { echo "FAIL: lemma2_memorizer T_ans=$t_an expected <= -499000"; exit 1; }
    fi
    if [ "$suite" = "energy_isolated" ]; then
        grep -q '^energy_status=ATTRIBUTED$' "$om_out"
        yj=$(sed -n 's/^Y_eval_milli_TJ=//p' "$om_out")
        [ "$yj" != "NONE" ] && [ "$yj" -gt 0 ] || { echo "FAIL: energy_isolated Y_eval_milli_TJ=$yj"; exit 1; }
    fi
    if [ "$suite" = "energy_contended" ]; then
        grep -q '^energy_status=REJECTED_UNATTRIBUTABLE$' "$om_out"
        grep -q '^Y_eval_milli_TJ=NONE$' "$om_out"
    fi
    rsha=$(sed -n 's/^receipt_sha256=//p' "$om_out")
    tid=$(sed -n 's/^T_ideal_ub=//p' "$om_out")
    tar=$(sed -n 's/^T_arith=//p' "$om_out")
    tan=$(sed -n 's/^T_ans=//p' "$om_out")
    est=$(sed -n 's/^energy_status=//p' "$om_out")
    eyj=$(sed -n 's/^Y_eval_milli_TJ=//p' "$om_out")
    echo "PARITY_PASS suite=${suite} diff_bytes=0 T_ideal_ub=${tid} T_arith=${tar} T_ans=${tan} energy=${est}:${eyj} receipt_sha256=${rsha}" >> "$RECEIPT.tmp"
    echo "PARITY_PASS: ${suite} (0-byte diff, T_ans=${tan}, receipt_sha256=${rsha})"
done

echo "=== 5. HOSTILE NEGATIVE CONTROLS ==="
for suite in bad_hash bad_zero_prob bad_row_sum; do
    set +e
    ./build/turing-verify "fixtures/${suite}/profile.tsv" "fixtures/${suite}/sealed_data.bin" "fixtures/${suite}/baseline.tvs" "fixtures/${suite}/candidate.tvs" > "build/${suite}.om.out" 2> "build/${suite}.om.err"
    rc_om=$?
    ./build/turing-verify-rs "fixtures/${suite}/profile.tsv" "fixtures/${suite}/sealed_data.bin" "fixtures/${suite}/baseline.tvs" "fixtures/${suite}/candidate.tvs" > "build/${suite}.rs.out" 2> "build/${suite}.rs.err"
    rc_rs=$?
    set -e
    [ "$rc_om" -ne 0 ] || { echo "FAIL: OM-2 accepted hostile fixture $suite"; exit 1; }
    [ "$rc_rs" -ne 0 ] || { echo "FAIL: Rust accepted hostile fixture $suite"; exit 1; }
    err_om=$(cat "build/${suite}.om.err")
    err_rs=$(cat "build/${suite}.rs.err")
    [ "$err_om" = "$err_rs" ] || { echo "FAIL: refusal mismatch on $suite ($err_om vs $err_rs)"; exit 1; }
    echo "HOSTILE_REFUSED suite=${suite} rc_om=${rc_om} rc_rs=${rc_rs} reason=${err_om}" >> "$RECEIPT.tmp"
    echo "HOSTILE_REFUSED: ${suite} (rc=${rc_om}, ${err_om})"
done

echo "=== 6. ED25519 SIGNATURE & TAMPER CONTROL ==="
sh scripts/sign_receipt.sh --keygen build/test_ed25519.priv.pem build/test_ed25519.pub.pem
sh scripts/sign_receipt.sh --sign build/test_ed25519.priv.pem build/markov16.om.out build/markov16.sig
sh scripts/sign_receipt.sh --verify build/test_ed25519.pub.pem build/markov16.om.out build/markov16.sig

cp build/markov16.om.out build/markov16.tampered
printf 'X' >> build/markov16.tampered
set +e
sh scripts/sign_receipt.sh --verify build/test_ed25519.pub.pem build/markov16.tampered build/markov16.sig >/dev/null 2>&1
tamper_rc=$?
set -e
[ "$tamper_rc" -ne 0 ] || { echo "FAIL: tampered receipt verified under Ed25519"; exit 1; }
echo "ED25519_SIG_GATE: PASS (valid_rc=0, tampered_rc=${tamper_rc})" >> "$RECEIPT.tmp"
echo "ED25519_SIG_GATE: PASS (valid verified, tampered rejected rc=${tamper_rc})"

echo "TURING_VERIFY_SUITE: PASS" >> "$RECEIPT.tmp"
mv -f "$RECEIPT.tmp" "$RECEIPT"
sha256sum "$RECEIPT" README.md om/turing_verify.om om/gen_public_fixtures.om rs/turing_verify_rs.rs scripts/sign_receipt.sh scripts/verify_all.sh > evidence/SHA256SUMS.txt
sha256sum -c evidence/SHA256SUMS.txt
echo "TURING_VERIFY_SUITE: PASS"
