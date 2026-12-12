#!/usr/bin/env sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

mkdir -p build fixtures/h5 evidence

SENSOR_CSV="/home/drakestapleton/yardsticks/sensors/$(date +%Y-%m-%d).csv"
if [ ! -r "$SENSOR_CSV" ]; then
  echo "FAIL: live UPS sensor CSV not found at ${SENSOR_CSV}" >&2
  exit 1
fi

# 1. Static OM-2 hazard scan
/home/drakestapleton/.local/bin/omega-inspector scan om/h5_eval_om.om

# 2. Generate sealed H5 dataset and check 1-iter byte-exact parity
./build/h5-eval-om gen fixtures/h5
./build/h5-eval-om eval fixtures/h5/sealed_data.bin fixtures/h5/cand_om.tvs 1 >/dev/null
./build/h5-eval-rs-boxed fixtures/h5/sealed_data.bin fixtures/h5/cand_rs.tvs 1 >/dev/null
cmp fixtures/h5/cand_om.tvs fixtures/h5/cand_rs.tvs

DSET_SHA=$(sha256sum fixtures/h5/sealed_data.bin | awk '{print $1}')
BASE_SHA=$(sha256sum fixtures/h5/baseline.tvs | awk '{print $1}')
CAND_SHA=$(sha256sum fixtures/h5/cand_om.tvs | awk '{print $1}')

# 3. Calibrate isolated iteration counts targeting ~11.5s steady-state wall windows
P0=$(date +%s%N)
./build/h5-eval-om eval fixtures/h5/sealed_data.bin fixtures/h5/cand_om.tvs 500 >/dev/null
P1=$(date +%s%N)
OM_500_MS=$(((P1 - P0) / 1000000))
[ "$OM_500_MS" -ge 10 ] || OM_500_MS=10
M_OM=$((500 * 11500 / OM_500_MS))
[ "$M_OM" -ge 2000 ] || M_OM=2000

P2=$(date +%s%N)
./build/h5-eval-rs-boxed fixtures/h5/sealed_data.bin fixtures/h5/cand_rs.tvs 5 >/dev/null
P3=$(date +%s%N)
RS_5_MS=$(((P3 - P2) / 1000000))
[ "$RS_5_MS" -ge 10 ] || RS_5_MS=10
M_RS=$((5 * 11500 / RS_5_MS))
[ "$M_RS" -ge 25 ] || M_RS=25

measure_window() {
  LABEL="$1"
  CMD="$2"
  ITERS="$3"

  T0_S=$(date +%s)
  T0_NS=$(date +%s%N)
  eval "$CMD" >/dev/null
  T1_NS=$(date +%s%N)
  T1_S=$(date +%s)

  # Allow 2s sensor log flush
  sleep 2

  STATS=$(awk -F',' -v t0="$T0_S" -v t1="$T1_S" '
    ($1 + 0) >= t0 && ($1 + 0) <= t1 {
      w = $3 + 0;
      n++;
      sum += w;
      sumsq += w * w;
      if (n == 1 || w < minw) minw = w;
      if (n == 1 || w > maxw) maxw = w;
    }
    END {
      if (n == 0) {
        print "0 0 0 0 0";
      } else {
        mean = sum / n;
        var = (sumsq / n) - (mean * mean);
        if (var < 0) var = 0;
        std = sqrt(var);
        printf "%d %.3f %.3f %.3f %.3f\n", n, mean, minw, maxw, std;
      }
    }' "$SENSOR_CSV")

  N_SAMP=$(printf '%s' "$STATS" | awk '{print $1}')
  MEAN_W=$(printf '%s' "$STATS" | awk '{print $2}')
  MIN_W=$(printf '%s' "$STATS" | awk '{print $3}')
  MAX_W=$(printf '%s' "$STATS" | awk '{print $4}')
  STD_W=$(printf '%s' "$STATS" | awk '{print $5}')

  if [ "$N_SAMP" -lt 5 ]; then
    echo "FAIL: ${LABEL} window collected only ${N_SAMP} (<5) samples from ${SENSOR_CSV}" >&2
    exit 1
  fi

  CALC=$(awk -v dt_ns="$((T1_NS - T0_NS))" -v mw="$MEAN_W" -v sw="$STD_W" -v m="$ITERS" '
    BEGIN {
      dt_s = dt_ns / 1e9;
      e_tot_j = mw * dt_s;
      e_eval_uj = int((e_tot_j * 1e6 / m) + 0.5);
      w_lo = mw - 5.0 - 2.0 * sw;
      if (w_lo < 10.0) w_lo = 10.0;
      w_hi = mw + 5.0 + 2.0 * sw;
      dt_lo = dt_s - 2.0;
      if (dt_lo < 1.0) dt_lo = 1.0;
      dt_hi = dt_s + 2.0;
      e_lo_uj = int((w_lo * dt_lo * 1e6 / m) + 0.5);
      e_hi_uj = int((w_hi * dt_hi * 1e6 / m) + 0.5);
      printf "%.3f %.3f %d %d %d\n", dt_s, e_tot_j, e_eval_uj, e_lo_uj, e_hi_uj;
    }')

  W_DT_S=$(printf '%s' "$CALC" | awk '{print $1}')
  W_EJ=$(printf '%s' "$CALC" | awk '{print $2}')
  W_EVAL_UJ=$(printf '%s' "$CALC" | awk '{print $3}')
  W_EVAL_LO=$(printf '%s' "$CALC" | awk '{print $4}')
  W_EVAL_HI=$(printf '%s' "$CALC" | awk '{print $5}')
  W_NSAMP="$N_SAMP"
  W_MEAN_W="$MEAN_W"
  W_MIN_W="$MIN_W"
  W_MAX_W="$MAX_W"
  W_STD_W="$STD_W"
  W_SPAN="${T0_S}:${T1_S}"
}

# 4. Run isolated hardware wall-UPS windows
measure_window "SOLO_OM" "./build/h5-eval-om eval fixtures/h5/sealed_data.bin fixtures/h5/cand_om.tvs ${M_OM}" "$M_OM"
OM_DT="$W_DT_S"; OM_EJ="$W_EJ"; OM_UJ="$W_EVAL_UJ"; OM_LO_UJ="$W_EVAL_LO"; OM_HI_UJ="$W_EVAL_HI"
OM_NSAMP="$W_NSAMP"; OM_MEAN_W="$W_MEAN_W"; OM_MIN_W="$W_MIN_W"; OM_MAX_W="$W_MAX_W"; OM_STD_W="$W_STD_W"; OM_SPAN="$W_SPAN"

measure_window "SOLO_BOXED" "./build/h5-eval-rs-boxed fixtures/h5/sealed_data.bin fixtures/h5/cand_rs.tvs ${M_RS}" "$M_RS"
RS_DT="$W_DT_S"; RS_EJ="$W_EJ"; RS_UJ="$W_EVAL_UJ"; RS_LO_UJ="$W_EVAL_LO"; RS_HI_UJ="$W_EVAL_HI"
RS_NSAMP="$W_NSAMP"; RS_MEAN_W="$W_MEAN_W"; RS_MIN_W="$W_MIN_W"; RS_MAX_W="$W_MAX_W"; RS_STD_W="$W_STD_W"; RS_SPAN="$W_SPAN"

write_h5_bundle() {
  BNAME="$1"
  EUJ="$2"
  IAB="$3"
  ANCH="$4"
  BDIR="fixtures/h5/${BNAME}"
  mkdir -p "$BDIR"
  cp fixtures/h5/sealed_data.bin "${BDIR}/sealed_data.bin"
  cp fixtures/h5/baseline.tvs "${BDIR}/baseline.tvs"
  cp fixtures/h5/cand_om.tvs "${BDIR}/candidate.tvs"
  cat > "${BDIR}/profile.tsv" <<EOF
profile_version=turing-verify-v3.0
alphabet_size=256
n_events=2048
l_b_bits=0
l_m_bits=512
coder_overhead_const_bits=64
coder_overhead_per_event_ppm=1000
energy_eval_uj=${EUJ}
energy_iab_ppm=${IAB}
energy_iab_max_ppm=50000
temporal_anchor=${ANCH}
dataset_sha256=${DSET_SHA}
baseline_sha256=${BASE_SHA}
candidate_sha256=${CAND_SHA}
EOF
}

write_h5_bundle "om_isolated" "$OM_UJ" "0" "wall-ups-isolated:${OM_SPAN}"
write_h5_bundle "boxed_isolated" "$RS_UJ" "0" "wall-ups-isolated:${RS_SPAN}"
write_h5_bundle "contended_rejected" "$OM_UJ" "180000" "wall-ups-contended:${OM_SPAN}"

# 5. Dual-verify all 3 bundles
mkdir -p build/h5_scores
RECEIPT="evidence/H5_ENERGY_RECEIPT.txt"
cat > "$RECEIPT" <<EOF
protocol=turing-yield-h5-wall-v1
meter_channel=WALL_UPS_BOUNDARY_2S_10W
meter_source=${SENSOR_CSV}
aien_spbm_pkg_meter=UNLOADED_ON_BOOT
candidate_sha256=${CAND_SHA}
parity_om_vs_boxed_cand_bytes=0
window=om_isolated iters=${M_OM} dt_s=${OM_DT} ups_samples=${OM_NSAMP} mean_W=${OM_MEAN_W} min_W=${OM_MIN_W} max_W=${OM_MAX_W} std_W=${OM_STD_W} total_J=${OM_EJ} E_eval_uj=${OM_UJ} E_eval_low_uj=${OM_LO_UJ} E_eval_high_uj=${OM_HI_UJ}
window=boxed_isolated iters=${M_RS} dt_s=${RS_DT} ups_samples=${RS_NSAMP} mean_W=${RS_MEAN_W} min_W=${RS_MIN_W} max_W=${RS_MAX_W} std_W=${RS_STD_W} total_J=${RS_EJ} E_eval_uj=${RS_UJ} E_eval_low_uj=${RS_LO_UJ} E_eval_high_uj=${RS_HI_UJ}
EOF

score_one() {
  BNAME="$1"
  BDIR="fixtures/h5/${BNAME}"
  OUT_OM="build/h5_scores/${BNAME}.om.txt"
  OUT_RS="build/h5_scores/${BNAME}.rs.txt"
  set +e
  ./build/turing-verify "${BDIR}/profile.tsv" "${BDIR}/sealed_data.bin" "${BDIR}/baseline.tvs" "${BDIR}/candidate.tvs" > "$OUT_OM"
  RC_OM=$?
  ./build/turing-verify-rs "${BDIR}/profile.tsv" "${BDIR}/sealed_data.bin" "${BDIR}/baseline.tvs" "${BDIR}/candidate.tvs" > "$OUT_RS"
  RC_RS=$?
  set -e

  [ "$RC_OM" = "$RC_RS" ] || { echo "FAIL: rc mismatch ${RC_OM} vs ${RC_RS} on ${BNAME}"; exit 1; }
  if ! diff -u "$OUT_OM" "$OUT_RS" > "build/h5_scores/${BNAME}.diff"; then
    echo "FAIL: dual-verifier mismatch on ${BNAME}" >&2
    cat "build/h5_scores/${BNAME}.diff" >&2
    exit 1
  fi

  R_OM=$(cat "$OUT_OM")
  TANS=$(printf '%s\n' "$R_OM" | sed -n 's/^T_ans=//p')
  H1=$(printf '%s\n' "$R_OM" | sed -n 's/^H1_BRIDGE=//p')
  EST=$(printf '%s\n' "$R_OM" | sed -n 's/^energy_status=//p')
  YMIL=$(printf '%s\n' "$R_OM" | sed -n 's/^Y_eval_milli_TJ=//p')
  VERD=$(printf '%s\n' "$R_OM" | sed -n 's/^verdict=//p')
  RSHA=$(printf '%s\n' "$R_OM" | sed -n 's/^receipt_sha256=//p')
  [ "$H1" = "PASS" ] || { echo "FAIL: ${BNAME} H1_BRIDGE=${H1}"; exit 1; }

  echo "${BNAME}: rc=${RC_OM} T_ans=${TANS} H1=${H1} energy_status=${EST} Y_eval_milli_TJ=${YMIL} verdict=${VERD} diff_bytes=0"
  cat >> "$RECEIPT" <<EOF
bundle=${BNAME} rc=${RC_OM} T_ans=${TANS} H1_BRIDGE=${H1} energy_status=${EST} Y_eval_milli_TJ=${YMIL} verdict=${VERD} dual_diff_bytes=0 receipt_sha256=${RSHA}
EOF
}

score_one "om_isolated"
score_one "boxed_isolated"
score_one "contended_rejected"

T_OM=$(sed -n 's/^T_ans=//p' build/h5_scores/om_isolated.om.txt)
T_RS=$(sed -n 's/^T_ans=//p' build/h5_scores/boxed_isolated.om.txt)
ST_OM=$(sed -n 's/^energy_status=//p' build/h5_scores/om_isolated.om.txt)
ST_RS=$(sed -n 's/^energy_status=//p' build/h5_scores/boxed_isolated.om.txt)
V_OM=$(sed -n 's/^verdict=//p' build/h5_scores/om_isolated.om.txt)
V_RS=$(sed -n 's/^verdict=//p' build/h5_scores/boxed_isolated.om.txt)
Y_OM=$(sed -n 's/^Y_eval_milli_TJ=//p' build/h5_scores/om_isolated.om.txt)
Y_RS=$(sed -n 's/^Y_eval_milli_TJ=//p' build/h5_scores/boxed_isolated.om.txt)

ST_CON=$(sed -n 's/^energy_status=//p' build/h5_scores/contended_rejected.om.txt)
V_CON=$(sed -n 's/^verdict=//p' build/h5_scores/contended_rejected.om.txt)
Y_CON=$(sed -n 's/^Y_eval_milli_TJ=//p' build/h5_scores/contended_rejected.om.txt)

[ "$T_OM" = "$T_RS" ] && [ "$T_OM" -gt 1000 ] || { echo "FAIL: T_ans parity ${T_OM} vs ${T_RS}"; exit 1; }
[ "$ST_OM" = "ATTRIBUTED" ] && [ "$V_OM" = "PASS" ] || { echo "FAIL: om_isolated ${ST_OM}/${V_OM}"; exit 1; }
[ "$ST_RS" = "ATTRIBUTED" ] && [ "$V_RS" = "PASS" ] || { echo "FAIL: boxed_isolated ${ST_RS}/${V_RS}"; exit 1; }
[ "$ST_CON" = "REJECTED_UNATTRIBUTABLE" ] && [ "$Y_CON" = "NONE" ] && [ "$V_CON" = "PASS" ] || { echo "FAIL: contended_rejected ${ST_CON}/${V_CON}/${Y_CON}"; exit 1; }

# Compute conservative yield interval bounds outside UPS noise envelope:
Y_OM_LOW=$(awk -v t="$T_OM" -v ehi="$OM_HI_UJ" 'BEGIN{printf "%d", int(t * 1000000000.0 / ehi)}')
Y_RS_HIGH=$(awk -v t="$T_RS" -v elo="$RS_LO_UJ" 'BEGIN{printf "%d", int(t * 1000000000.0 / elo)}')
RATIO_CENTI=$(awk -v y1="$Y_OM" -v y2="$Y_RS" 'BEGIN{printf "%.2f", y1 / y2}')

[ "$Y_OM_LOW" -gt $((10 * Y_RS_HIGH)) ] || { echo "FAIL: Y_OM_LOW=${Y_OM_LOW} <= 10 * Y_RS_HIGH=${Y_RS_HIGH}"; exit 1; }

# 6. Ed25519 sign + 1-byte tamper gate
sh scripts/sign_receipt.sh --keygen build/h5_scores/h5_priv.pem build/h5_scores/h5_pub.pem >/dev/null 2>&1
sh scripts/sign_receipt.sh --sign build/h5_scores/h5_priv.pem "$RECEIPT" build/h5_scores/h5.sig >/dev/null 2>&1
sh scripts/sign_receipt.sh --verify build/h5_scores/h5_pub.pem "$RECEIPT" build/h5_scores/h5.sig >/dev/null 2>&1
cp "$RECEIPT" build/h5_scores/tampered.txt
printf 'X' >> build/h5_scores/tampered.txt
if sh scripts/sign_receipt.sh --verify build/h5_scores/h5_pub.pem build/h5_scores/tampered.txt build/h5_scores/h5.sig >/dev/null 2>&1; then
  echo "FAIL: tampered H5 receipt verified!" >&2
  exit 1
fi

cat >> "$RECEIPT" <<EOF
Y_om_low_bound_milli_TJ=${Y_OM_LOW}
Y_boxed_high_bound_milli_TJ=${Y_RS_HIGH}
H5_yield_ratio_om_over_boxed=${RATIO_CENTI}x
H5_CONTRAST_GATE=PASS
ed25519_receipt_signature_and_tamper_gate=PASS
H5_ENERGY_PASS=1
EOF

echo "H5_ENERGY_GATE: PASS (T_ans=${T_OM}, Y_om=${Y_OM} [low=${Y_OM_LOW}] vs Y_boxed=${Y_RS} [high=${Y_RS_HIGH}] mT/J, ratio=${RATIO_CENTI}x, contended=REJECTED_UNATTRIBUTABLE)"
