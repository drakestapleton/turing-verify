#!/usr/bin/env sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

mkdir -p build fixtures/cexp1 evidence

# 1. Static OM-2 hazard scan
/home/drakestapleton/.local/bin/omega-inspector scan om/cexp1_bench.om

# 2. Unsealed 1-sequence calibration + 30x12 full paired run (574,560 obs)
CAL_OUT=$(timeout 30s ./build/cexp1-bench calibrate)
echo "$CAL_OUT"
timeout 120s ./build/cexp1-bench run > build/cexp1_run_stdout.txt
cat build/cexp1_raw_receipt.txt

CLIP_PPM=$(sed -n 's/.*clip_ppm=\([0-9]*\).*/\1/p' build/cexp1_raw_receipt.txt)
WALL_MS=$(sed -n 's/.*wall_ms=\([0-9]*\).*/\1/p' build/cexp1_raw_receipt.txt)
CEIL_MS=$(sed -n 's/.*ceiling_ms=\([0-9]*\).*/\1/p' build/cexp1_raw_receipt.txt)
ABORTS=$(grep '^aborts_free=0 aborts_retain=0 aborts_neural=0$' build/cexp1_raw_receipt.txt || true)

[ -n "$CLIP_PPM" ] && [ "$CLIP_PPM" -le 50000 ] || { echo "FAIL: clip_ppm=${CLIP_PPM} > 50000"; exit 1; }
[ -n "$WALL_MS" ] && [ -n "$CEIL_MS" ] && [ "$WALL_MS" -le "$CEIL_MS" ] || { echo "FAIL: wall_ms=${WALL_MS} > ceiling_ms=${CEIL_MS}"; exit 1; }
[ -n "$ABORTS" ] || { echo "FAIL: non-zero aborts in CEXP-1"; exit 1; }

# 3. Cross-verify all 9 Seq-0 exported TVD1/TVS1 bundles with OM-2 + Rust
TMP_S="build/cexp1_scores"
mkdir -p "$TMP_S"
RECEIPT="evidence/CEXP1_RECEIPT.txt"
cp build/cexp1_raw_receipt.txt "$RECEIPT"
cat >> "$RECEIPT" <<EOF
calibration=${CAL_OUT}
dual_verifier_cross_checks=9
EOF

BUNDLE_COUNT=0
for TASK in 0 5 11; do
  for COMP in lib_free lib_retain neural_preq; do
    BNAME="seq0_t${TASK}_${COMP}"
    DIR="fixtures/cexp1/${BNAME}"
    OUT_OM="${TMP_S}/${BNAME}.om.txt"
    OUT_RS="${TMP_S}/${BNAME}.rs.txt"
    ./build/turing-verify "${DIR}/profile.tsv" "${DIR}/sealed_data.bin" "${DIR}/baseline.tvs" "${DIR}/candidate.tvs" > "$OUT_OM"
    ./build/turing-verify-rs "${DIR}/profile.tsv" "${DIR}/sealed_data.bin" "${DIR}/baseline.tvs" "${DIR}/candidate.tvs" > "$OUT_RS"

    if ! diff -u "$OUT_OM" "$OUT_RS" > "${TMP_S}/${BNAME}.diff"; then
      echo "FAIL: dual-verifier mismatch on ${BNAME}" >&2
      cat "${TMP_S}/${BNAME}.diff" >&2
      exit 1
    fi

    R_OM=$(cat "$OUT_OM")
    H1=$(printf '%s\n' "$R_OM" | sed -n 's/^H1_BRIDGE=//p')
    TANS=$(printf '%s\n' "$R_OM" | sed -n 's/^T_ans=//p')
    TIDL=$(printf '%s\n' "$R_OM" | sed -n 's/^T_ideal_ub=//p')
    LANS=$(printf '%s\n' "$R_OM" | sed -n 's/^L_ans_M_bits=//p')
    RSHA=$(printf '%s\n' "$R_OM" | sed -n 's/^receipt_sha256=//p')
    [ "$H1" = "PASS" ] || { echo "FAIL: ${BNAME} H1_BRIDGE=${H1}"; exit 1; }

    echo "CEXP1_DUAL_PARITY: ${BNAME} T_ans=${TANS} L_ans_M=${LANS} H1=${H1} diff_bytes=0 sha256=${RSHA}"
    cat >> "$RECEIPT" <<EOF
bundle=${BNAME} T_ideal_ub=${TIDL} T_ans=${TANS} L_ans_M_bits=${LANS} H1_BRIDGE=${H1} dual_diff_bytes=0 receipt_sha256=${RSHA}
EOF
    BUNDLE_COUNT=$((BUNDLE_COUNT + 1))
  done
done

# 4. Ed25519 receipt signing & 1-byte tamper gate
sh scripts/sign_receipt.sh --keygen "${TMP_S}/cexp1_priv.pem" "${TMP_S}/cexp1_pub.pem" >/dev/null 2>&1
sh scripts/sign_receipt.sh --sign "${TMP_S}/cexp1_priv.pem" "$RECEIPT" "${TMP_S}/cexp1.sig" >/dev/null 2>&1
sh scripts/sign_receipt.sh --verify "${TMP_S}/cexp1_pub.pem" "$RECEIPT" "${TMP_S}/cexp1.sig" >/dev/null 2>&1
cp "$RECEIPT" "${TMP_S}/tampered.txt"
printf 'X' >> "${TMP_S}/tampered.txt"
if sh scripts/sign_receipt.sh --verify "${TMP_S}/cexp1_pub.pem" "${TMP_S}/tampered.txt" "${TMP_S}/cexp1.sig" >/dev/null 2>&1; then
  echo "FAIL: tampered CEXP1 receipt verified!" >&2
  exit 1
fi

cat >> "$RECEIPT" <<EOF
ed25519_receipt_signature_and_tamper_gate=PASS
CEXP1_BENCH_PASS=1
EOF

echo "CEXP1_SUITE: PASS (bundles=${BUNDLE_COUNT}/9 diff=0 H1=PASS wall_ms=${WALL_MS} <= ceil_ms=${CEIL_MS})"
