#!/usr/bin/env sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

DRAND_URL="https://api.drand.sh/52db9ba70e0cc0f6eaf7803dd07447a1f5477735fd3f661792ba94600c84e971/public/latest"

fetch_drand() {
  JSON=$(curl -sS --max-time 8 "$DRAND_URL")
  D_ROUND=$(printf '%s' "$JSON" | sed -n 's/.*"round":\([0-9][0-9]*\).*/\1/p')
  D_RAND=$(printf '%s' "$JSON" | sed -n 's/.*"randomness":"\([0-9a-fA-F]\{64\}\)".*/\1/p')
  if [ -z "$D_ROUND" ] || [ -z "$D_RAND" ]; then
    echo "FAIL: invalid drand response: $JSON" >&2
    exit 1
  fi
}

mkdir -p build/delta fixtures/delta evidence

# 1. Capture pre-freeze external beacon round BEFORE running freeze
fetch_drand
PRE_ROUND="$D_ROUND"
PRE_RAND="$D_RAND"

# 2. Freeze base G (320,000 bits), compact adapter (576 bits), bloated adapter (256,000 bits)
FREEZE_LINE=$(./build/delta-turing-exp freeze)
echo "$FREEZE_LINE"

SZ_BG=$(stat -c '%s' build/delta/base_G.bin)
SZ_AC=$(stat -c '%s' build/delta/adapter_compact.bin)
SZ_AB=$(stat -c '%s' build/delta/adapter_bloated.bin)
[ "$SZ_BG" = "40000" ] || { echo "FAIL: base_G.bin size $SZ_BG != 40000"; exit 1; }
[ "$SZ_AC" = "72" ] || { echo "FAIL: adapter_compact.bin size $SZ_AC != 72"; exit 1; }
[ "$SZ_AB" = "32000" ] || { echo "FAIL: adapter_bloated.bin size $SZ_AB != 32000"; exit 1; }

HASH_PRE=$(sha256sum build/delta/base_G.bin build/delta/adapter_compact.bin build/delta/adapter_bloated.bin)
COMMIT_TIME=$(date -u +%Y-%m-%dT%H:%M:%SZ)
cat > build/delta/pre_freeze_commit.txt <<EOF
commit_utc=${COMMIT_TIME}
pre_freeze_drand_round=${PRE_ROUND}
pre_freeze_drand_randomness=${PRE_RAND}
base_G_bytes=${SZ_BG}
adapter_compact_bytes=${SZ_AC}
adapter_bloated_bytes=${SZ_AB}
${HASH_PRE}
EOF

# 3. Poll live drand quicknet until a strictly newer round arrives (max 15s)
POST_ROUND=""
POST_RAND=""
TRIES=0
while [ "$TRIES" -lt 15 ]; do
  sleep 1
  fetch_drand
  if [ "$D_ROUND" -gt "$PRE_ROUND" ]; then
    POST_ROUND="$D_ROUND"
    POST_RAND="$D_RAND"
    break
  fi
  TRIES=$((TRIES + 1))
done

if [ -z "$POST_ROUND" ]; then
  echo "FAIL: drand round did not advance past ${PRE_ROUND} within 15s" >&2
  exit 1
fi

# 4. Verify frozen artifacts did not change after PRE_ROUND
HASH_POST=$(sha256sum build/delta/base_G.bin build/delta/adapter_compact.bin build/delta/adapter_bloated.bin)
if [ "$HASH_PRE" != "$HASH_POST" ]; then
  echo "FAIL: frozen checkpoint hashes mutated between pre-freeze and post-freeze!" >&2
  exit 1
fi

# 5. Materialize post-freeze sealed corpora + Delta-Turing bundles
EVAL_LINE=$(./build/delta-turing-exp eval "$POST_ROUND" "$POST_RAND")
echo "$EVAL_LINE"

extract_field() {
  printf '%s\n' "$1" | sed -n "s/^$2=//p"
}

TMP_OUT="build/delta/scores"
mkdir -p "$TMP_OUT"

RECEIPT_FILE="evidence/DELTA_TURING_RECEIPT.txt"
cat > "$RECEIPT_FILE" <<EOF
protocol=delta-turing-drand-v1
pre_freeze_drand_round=${PRE_ROUND}
pre_freeze_drand_randomness=${PRE_RAND}
post_freeze_drand_round=${POST_ROUND}
post_freeze_drand_randomness=${POST_RAND}
causal_order=POST_ROUND_GT_PRE_ROUND:PASS
checkpoint_freeze_immutability=PASS
EOF

for BUNDLE in delta_compact delta_bloated delta_null full_base_wall; do
  DIR="fixtures/delta/${BUNDLE}"
  OUT_OM="${TMP_OUT}/${BUNDLE}.om.txt"
  OUT_RS="${TMP_OUT}/${BUNDLE}.rs.txt"
  ./build/turing-verify "${DIR}/profile.tsv" "${DIR}/sealed_data.bin" "${DIR}/baseline.tvs" "${DIR}/candidate.tvs" > "$OUT_OM"
  ./build/turing-verify-rs "${DIR}/profile.tsv" "${DIR}/sealed_data.bin" "${DIR}/baseline.tvs" "${DIR}/candidate.tvs" > "$OUT_RS"

  if ! diff -u "$OUT_OM" "$OUT_RS" > "${TMP_OUT}/${BUNDLE}.diff"; then
    echo "FAIL: dual-verifier mismatch on ${BUNDLE}" >&2
    cat "${TMP_OUT}/${BUNDLE}.diff" >&2
    exit 1
  fi

  R_OM=$(cat "$OUT_OM")
  H1=$(extract_field "$R_OM" "H1_BRIDGE")
  ANCH=$(extract_field "$R_OM" "temporal_anchor")
  TANS=$(extract_field "$R_OM" "T_ans")
  TIDL=$(extract_field "$R_OM" "T_ideal_ub")
  LB_B=$(extract_field "$R_OM" "L_ans_B_bits")
  LM_M=$(extract_field "$R_OM" "L_ans_M_bits")
  RSHA=$(extract_field "$R_OM" "receipt_sha256")
  LMOD=$(sed -n 's/^l_m_bits=//p' "${DIR}/profile.tsv")
  LBASE=$(sed -n 's/^l_b_bits=//p' "${DIR}/profile.tsv")
  NEV=$(sed -n 's/^n_events=//p' "${DIR}/profile.tsv")

  [ "$H1" = "PASS" ] || { echo "FAIL: ${BUNDLE} H1_BRIDGE=${H1}"; exit 1; }
  [ "$ANCH" = "drand:${POST_ROUND}:${POST_RAND}" ] || { echo "FAIL: ${BUNDLE} anchor=${ANCH}"; exit 1; }

  echo "${BUNDLE}: n_events=${NEV} L_B_cost=${LBASE} L_M_cost=${LMOD} L_ans_B=${LB_B} L_ans_M=${LM_M} T_ideal_ub=${TIDL} T_ans=${TANS} H1=${H1} diff_bytes=0 sha256=${RSHA}"
  cat >> "$RECEIPT_FILE" <<EOF
bundle=${BUNDLE} n_events=${NEV} l_b_bits=${LBASE} l_m_bits=${LMOD} L_ans_B_bits=${LB_B} L_ans_M_bits=${LM_M} T_ideal_ub=${TIDL} T_ans=${TANS} H1_BRIDGE=${H1} dual_diff_bytes=0 receipt_sha256=${RSHA}
EOF
done

# 6. Enforce exact Delta-Turing hypotheses & negative controls
T_COMPACT=$(extract_field "$(cat "${TMP_OUT}/delta_compact.om.txt")" "T_ans")
T_BLOATED=$(extract_field "$(cat "${TMP_OUT}/delta_bloated.om.txt")" "T_ans")
T_NULL=$(extract_field "$(cat "${TMP_OUT}/delta_null.om.txt")" "T_ans")
T_WALL=$(extract_field "$(cat "${TMP_OUT}/full_base_wall.om.txt")" "T_ans")

[ "$T_COMPACT" -gt 1000 ] || { echo "FAIL: delta_compact T_ans=${T_COMPACT} <= 1000"; exit 1; }
[ "$T_BLOATED" -lt 0 ] || { echo "FAIL: delta_bloated T_ans=${T_BLOATED} >= 0"; exit 1; }
[ "$T_NULL" -le 0 ] || { echo "FAIL: delta_null T_ans=${T_NULL} > 0"; exit 1; }
[ "$T_WALL" -lt -200000 ] || { echo "FAIL: full_base_wall T_ans=${T_WALL} >= -200000"; exit 1; }

# 7. Cryptographic Ed25519 signing + 1-byte tamper rejection gate
sh scripts/sign_receipt.sh --keygen "${TMP_OUT}/ed_priv.pem" "${TMP_OUT}/ed_pub.pem" >/dev/null 2>&1
sh scripts/sign_receipt.sh --sign "${TMP_OUT}/ed_priv.pem" "$RECEIPT_FILE" "${TMP_OUT}/delta_receipt.sig" >/dev/null 2>&1
sh scripts/sign_receipt.sh --verify "${TMP_OUT}/ed_pub.pem" "$RECEIPT_FILE" "${TMP_OUT}/delta_receipt.sig" >/dev/null 2>&1
cp "$RECEIPT_FILE" "${TMP_OUT}/tampered.txt"
printf 'X' >> "${TMP_OUT}/tampered.txt"
if sh scripts/sign_receipt.sh --verify "${TMP_OUT}/ed_pub.pem" "${TMP_OUT}/tampered.txt" "${TMP_OUT}/delta_receipt.sig" >/dev/null 2>&1; then
  echo "FAIL: tampered delta receipt verified!" >&2
  exit 1
fi

cat >> "$RECEIPT_FILE" <<EOF
ed25519_receipt_signature_and_tamper_gate=PASS
DELTA_TURING_PASS=1
EOF

echo "DELTA_TURING_GATE: PASS (compact=${T_COMPACT} > 1000, bloated=${T_BLOATED} < 0, null=${T_NULL} <= 0, base_wall=${T_WALL} < -200000)"
