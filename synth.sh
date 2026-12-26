#!/usr/bin/env bash
# Yosys cell counts + iCE40 HX8K place-and-route timing estimate.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
for t in filter_sum filter_sum_pipe filter_sum_x4; do
  echo -n "$t generic cells: "
  yosys -p "read_verilog -sv rtl/$t.sv; synth -top $t; stat" 2>&1 \
    | grep 'Number of cells' | tail -1 | awk '{print $NF}'
done
run() {
  name=$1; def=$2; src=$3
  yosys -q -p "read_verilog -sv $def rtl/timing_wrapper.sv rtl/$src; \
    synth_ice40 -top timing_wrapper -json build/$name.json"
  # nextpnr exits nonzero when the 200 MHz target is missed; the log
  # still reports the achieved max frequency, which is what we want.
  nextpnr-ice40 --hx8k --package ct256 --json build/$name.json \
    --freq 200 --asc build/$name.asc > "build/$name.pnr.log" 2>&1 || true
  echo -n "$name iCE40: "
  grep -E 'ICESTORM_LC: *[0-9]+/' "build/$name.pnr.log" | tail -1
  grep -E 'Max frequency' "build/$name.pnr.log" | tail -1
}
run simple "" filter_sum.sv
run pipe "-DVARIANT_PIPE" filter_sum_pipe.sv
run x4 "-DVARIANT_X4" filter_sum_x4.sv
