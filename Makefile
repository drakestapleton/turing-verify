OMC ?= /home/drakestapleton/omega-mv/seed/out/omc
RUSTC ?= rustc

.PHONY: all build verify exp002 delta-turing clean

all: build

build: build/turing-verify build/gen-public-fixtures build/turing-verify-rs build/exp002-crossover build/delta-turing-exp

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

build/turing-verify-rs: rs/turing_verify_rs.rs
	@mkdir -p build
	$(RUSTC) --edition 2021 -O -D warnings rs/turing_verify_rs.rs -o $@

verify: build
	sh scripts/verify_all.sh

exp002: build
	sh scripts/run_exp002.sh

delta-turing: build
	sh scripts/run_delta_turing.sh

clean:
	rm -rf build fixtures
