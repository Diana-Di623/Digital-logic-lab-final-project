#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -r -- "$scratch"' EXIT

compile_options=()
run_options=()
if [[ -n "${LAB12_IVL_LIB:-}" ]]; then
    compile_options=(-B "$LAB12_IVL_LIB")
    run_options=(-M "$LAB12_IVL_LIB")
fi

run() {
    local test=$1
    shift
    "${LAB12_IVERILOG:-iverilog}" "${compile_options[@]}" -g2012 -s "$test" \
        -o "$scratch/$test.vvp" rtl/*.v top/*.v sim/storage_models.sv "$@"
    "${LAB12_VVP:-vvp}" "${run_options[@]}" "$scratch/$test.vvp"
}

run axi_lite_tb sim/axi_lite_tb.sv
run axi_expand_tb sim/axi_expand_tb.sv
run hw_test_tb sim/hw_test_tb.sv
run storage_test_tb sim/storage_test_tb.sv
run expansion_tb sim/expansion_tb.sv
run expansion_tb -Pexpansion_tb.CARD_PRESENT=0 sim/expansion_tb.sv
run shell_tb sim/shell_tb.sv
run piano_load_tb sim/piano_load_tb.v
