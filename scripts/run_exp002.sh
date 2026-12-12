#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 Drake Stapleton (AIEN / aien-dev)
# Run EXP-002 stochastic law discovery + post-freeze interventional crossover through dual verifiers.

set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT_DIR"

OMC="${OMC:-/home/drakestapleton/omega-mv/seed/out/omc}"
INSPECTOR="${INSPECTOR:-/home/drakestapleton/.local/bin/omega-inspector}"
mkdir -p build/exp002 evidence

echo "=== 1. BUILD EXP-002 GENERATOR ==="
"$OMC" < om/exp002_crossover.om > build/exp002-crossover.tmp
chmod +x build/exp002-crossover.tmp
mv -f build/exp002-crossover.tmp build/exp002-crossover

if [ -x "$INSPECTOR" ]; then
    "$INSPECTOR" scan om/exp002_crossover.om
fi

echo "=== 2. GENERATE ALL EXP-002 BUNDLES (PURE OM-2) ==="
./build/exp002-crossover

RECEIPT="evidence/EXP002_CROSSOVER_RECEIPT.txt"
: > "$RECEIPT.tmp"
{
    echo "receipt: EXP002_SECTION6_CROSSOVER_V3"
    echo "commit: $(git rev-parse --short=12 HEAD 2>/dev/null || echo uncommitted)"
    echo "omc_sha256: $(sha256sum "$OMC" | awk '{print $1}')"
    echo "kind: public deterministic generator + dual-verifier bit-exact receipts (Pure OM-2 + Rust)"
} >> "$RECEIPT.tmp"

RESULTS="build/exp002/results.tsv"
: > "$RESULTS"

echo "=== 3. DUAL-VERIFIER SCORING (44 BUNDLES) ==="
while IFS='	' read -r world regime model n kb km dir; do
    base=$(basename "$dir")
    om_out="build/exp002/${base}.om.out"
    rs_out="build/exp002/${base}.rs.out"
    ./build/turing-verify "$dir/profile.tsv" "$dir/sealed_data.bin" "$dir/baseline.tvs" "$dir/candidate.tvs" > "$om_out"
    ./build/turing-verify-rs "$dir/profile.tsv" "$dir/sealed_data.bin" "$dir/baseline.tvs" "$dir/candidate.tvs" > "$rs_out"
    diff -u "$om_out" "$rs_out"
    grep -q '^H1_BRIDGE=PASS$' "$om_out"
    grep -q '^verdict=PASS$' "$om_out"

    lib=$(sed -n 's/^L_ideal_B_ub=//p' "$om_out")
    lim=$(sed -n 's/^L_ideal_M_ub=//p' "$om_out")
    tid=$(sed -n 's/^T_ideal_ub=//p' "$om_out")
    tar=$(sed -n 's/^T_arith=//p' "$om_out")
    tan=$(sed -n 's/^T_ans=//p' "$om_out")
    rsha=$(sed -n 's/^receipt_sha256=//p' "$om_out")

    # Exact raw held-out log-loss improvement (bits) and BIC gain (bits) over declared B
    metrics=$(awk -v lib="$lib" -v lim="$lim" -v n="$n" -v kb="$kb" -v km="$km" 'BEGIN {
        raw = (lib - lim) / 1000000.0;
        log2n = log(n) / log(2.0);
        bic = raw - 0.5 * (km - kb) * log2n;
        printf "%.3f\t%.3f", raw, bic;
    }')
    raw_bits=$(printf '%s' "$metrics" | cut -f1)
    bic_bits=$(printf '%s' "$metrics" | cut -f2)

    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$world" "$regime" "$model" "$n" "$kb" "$km" "$raw_bits" "$bic_bits" "$tid" "$tar" "$tan" "$rsha" >> "$RESULTS"
    echo "ROW ${world} ${regime} ${model} N=${n}: raw_gain=${raw_bits} bic_gain=${bic_bits} T_ans=${tan} rsha=${rsha}" >> "$RECEIPT.tmp"
    echo "${world}/${regime}/${model}/N=${n}: raw=${raw_bits} bic=${bic_bits} T_ans=${tan} (0B diff)"
done < fixtures/exp002/manifest.tsv

echo "=== 4. VERIFY SECTION 6 CROSSOVER, INTERVENTION TRANSFER, NULL & DRIFT GATES ==="
awk -F'\t' '
function check_crossover(n, mnn,    rc, rm, tc, tm, ic, im) {
    rc = raw["ou:iid:compact:" n]; rm = raw["ou:iid:" mnn ":" n];
    tc = tans["ou:iid:compact:" n]; tm = tans["ou:iid:" mnn ":" n];
    ic = tans["ou:interv:compact:" n]; im = tans["ou:interv:" mnn ":" n];
    irc = raw["ou:interv:compact:" n]; irm = raw["ou:interv:" mnn ":" n];
    if (rm > rc && tc > tm && ic > 0 && ic > im + 500 && irc > irm) {
        printf("CROSSOVER_PASS N=%s model=%s iid_raw(comp=%.3f < %s=%.3f) iid_Tans(comp=%d > %s=%d) interv_Tans(comp=%d vs %s=%d)\n",
               n, mnn, rc, mnn, rm, tc, mnn, tm, ic, mnn, im);
        return 1;
    }
    return 0;
}
{
    k = $1 ":" $2 ":" $3 ":" $4;
    raw[k] = $7 + 0.0;
    bic[k] = $8 + 0.0;
    tans[k] = $11 + 0;
}
END {
    found_cross = 0;
    split("512 1024 2048 4096", ns, " ");
    split("nn_h8 nn_h32 nn_h128", ms, " ");
    for (i = 1; i <= 4; i++) {
        for (j = 1; j <= 3; j++) {
            if (check_crossover(ns[i], ms[j])) found_cross++;
        }
    }
    if (found_cross < 1) {
        print "CROSSOVER_FAIL: no regime satisfied raw(nn)>raw(comp) AND Tans(comp)>Tans(nn) AND interv(comp)>interv(nn)+500";
        exit 1;
    }
    null_fp = 0;
    for (s = 1; s <= 5; s++) {
        tc = tans["null" s ":iid:compact:1024"];
        tm = tans["null" s ":iid:nn_h8:1024"];
        printf("NULL_CHECK seed=%d compact_Tans=%d nn_h8_Tans=%d\n", s, tc, tm);
        if (tc > 0 || tm > 0) null_fp++;
    }
    if (null_fp != 0) {
        printf("NULL_FAIL: false positives=%d/5\n", null_fp);
        exit 1;
    }
    printf("NULL_WORLD_GATE: PASS (0/5 false positives)\n");
    dc = tans["drift:iid:drift_comp:2048"];
    dm = tans["drift:iid:nn_h16:2048"];
    if (!(dc > 0 && dc > dm)) {
        printf("DRIFT_FAIL: drift_comp=%d nn_h16=%d\n", dc, dm);
        exit 1;
    }
    printf("DRIFT_WORLD_GATE: PASS (drift_comp=%d > nn_h16=%d)\n", dc, dm);
    printf("EXP002_CROSSOVER_PASS regimes=%d\n", found_cross);
}
' "$RESULTS" | tee -a "$RECEIPT.tmp"

mv -f "$RECEIPT.tmp" "$RECEIPT"
sh scripts/sign_receipt.sh --keygen build/exp002_ed.priv.pem build/exp002_ed.pub.pem
sh scripts/sign_receipt.sh --sign build/exp002_ed.priv.pem "$RECEIPT" build/exp002_receipt.sig
sh scripts/sign_receipt.sh --verify build/exp002_ed.pub.pem "$RECEIPT" build/exp002_receipt.sig
echo "EXP002_SUITE: PASS"
