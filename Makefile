OMC ?= /home/drakestapleton/omega-mv/seed/out/omc
RUSTC ?= rustc

.PHONY: all build verify exp002 delta-turing cexp1 h5-energy clean

all: build

build: build/turing-verify build/gen-public-fixtures build/turing-verify-rs build/exp002-crossover build/delta-turing-exp build/cexp1-bench build/h5-eval-om build/h5-eval-rs-boxed

build/turing-verify: om/turing_verify.om $(OMC)
	@mkdir -p build
	$(OMC) < om/turing_verify.om > $@.tmp && chmod +x $@.tmp && mv -f $@.tmp $@

build/gen-public-fixtures: om/gen_public_fixtures.om $(OMC)
	@mkdir -p build
	$(OMC) < om/gen_public_fixtures.om > $@.tmp && chmod +x $@.tmp && mv -f $@.tmp $@

build/exp002-crossover: om/exp002_crossover.om $(OMC)
	@mkdir -p build
	$(OMC) < om/exp002_crossover.om > $@.tmp && chmod +x $@.tmp && mv -f $@.tmp $@

build/delta-turing-exp: om/delta_turing_exp.om $(OMC)
	@mkdir -p build
	$(OMC) < om/delta_turing_exp.om > $@.tmp && chmod +x $@.tmp && mv -f $@.tmp $@

build/cexp1-bench: om/cexp1_bench.om $(OMC)
	@mkdir -p build
	$(OMC) < om/cexp1_bench.om > $@.tmp && chmod +x $@.tmp && mv -f $@.tmp $@

build/h5-eval-om: om/h5_eval_om.om $(OMC)
	@mkdir -p build
	$(OMC) < om/h5_eval_om.om > $@.tmp && chmod +x $@.tmp && mv -f $@.tmp $@

build/h5-eval-rs-boxed: rs/h5_eval_baseline_rs.rs
	@mkdir -p build
	$(RUSTC) --edition 2021 -C opt-level=0 -D warnings rs/h5_eval_baseline_rs.rs -o $@

build/turing-verify-rs: rs/turing_verify_rs.rs
	@mkdir -p build
	$(RUSTC) --edition 2021 -O -D warnings rs/turing_verify_rs.rs -o $@

verify: build
	sh scripts/verify_all.sh

exp002: build
	sh scripts/run_exp002.sh

delta-turing: build
	sh scripts/run_delta_turing.sh

cexp1: build
	sh scripts/run_cexp1.sh

h5-energy: build
	sh scripts/run_h5_energy.sh

clean:
	rm -rf build fixtures
