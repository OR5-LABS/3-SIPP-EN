# ============================================================================
# 3-SIPP-EN Top-Level Makefile (matching 3-SIPP-ES structure)
# ============================================================================

SHELL := /usr/bin/env bash
PYTHON ?= python3

.PHONY: formal all sim debug rvfi test clean help

all: sim

sim:
	./build.sh

debug:
	./run_debug.sh

rvfi:
	./run_rvfi.sh

test:
	./run_tests.sh

clean:
	rm -rf sim build/test-logs programs/build

help:
	@echo "3-SIPP-EN Build System"
	@echo "Targets:"
	@echo "  make sim        - Run baseline SmartNIC smoke test in Verilator"
	@echo "  make debug      - Run direct Debug-Module check (positive + negative)"
	@echo "  make rvfi       - Run RISC-V Formal Interface check (positive + negative)"
	@echo "  make test       - Run regression test runner against tests/expected.txt"
	@echo "  make clean      - Remove build and simulation artifacts"

formal:
	chmod +x formal/run_formal.sh && ./formal/run_formal.sh

cocotb:
	mkdir -p sim
	$(MAKE) -C dv/cocotb VLT_VERSION=5.049

rand-cosim:
	python3 dv/riscv_dv/gen_and_cosim.py --seeds 5

coverage:
	./tests/run_coverage.sh
