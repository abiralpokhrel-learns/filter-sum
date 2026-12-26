# filter-sum

Hardware block that computes `SELECT SUM(x), COUNT(*) WHERE x > threshold`
on a stream of signed 32-bit values. A batch goes in one beat at a time,
one result comes out. Built following a step-by-step build guide
(simple → pipelined → four lanes), all three versions kept side by side.

## Interface

| Signal | Dir | Meaning |
| --- | --- | --- |
| `clk`, `rst_n` | in | Clock, active-low reset |
| `threshold` | in | Keep values strictly greater than this; hold steady during a batch |
| `in_valid` / `in_ready` | in / out | A beat moves only when both are 1 |
| `in_data`, `in_keep` | in | Value(s), and which lanes count |
| `in_last` | in | Marks the final beat of a batch |
| `out_valid` / `out_ready` | out / in | Result moves only when both are 1 |
| `out_sum`, `out_count`, `out_overflow` | out | Answer; overflow flag is sticky for the batch, sum wraps |

An empty batch is one transfer with `in_keep = 0`, `in_last = 1`.
Parameters: `W` (value width, 32), `SUM_W` (64), `CNT_W` (32).

## Variants

```
                 threshold
                     │
 in_data ──► compare x > thr ──► sign-extend ──► accumulate ──► out_sum
 in_keep ──────────┘   (drop if keep=0)            │            out_count
 in_last ──────────────────────────────────────────┘            out_overflow
```

- `rtl/filter_sum.sv` — simple, 1 value/clock. Accumulator doubles as the
  output register, so input stalls while a result waits.
- `rtl/filter_sum_pipe.sv` — pipelined, 1 value/clock sustained. Stage 1
  registers the value and compare result, stage 2 accumulates into a
  separate accumulator, so the next batch can start while a result waits.
  Only a `last` beat stalls if the output register is still occupied.
- `rtl/filter_sum_x4.sv` — four lanes, 4 values/clock. `in_data` packs
  4×32-bit lanes (lane 0 low), `in_keep[3:0]` masks lanes (partial final
  beat, empty batch). Lanes filter separately, then an adder tree
  (two pairs, then pair totals) with widened intermediates (W+1, W+2)
  so the tree itself cannot overflow. Needs `SUM_W >= W+3`.

All variants carry an assertion (Verilator `--assert`): the result stays
stable while `out_valid && !out_ready`.

## Results

Measured 2026-12-26. Cells: Yosys 0.33 generic `synth`. Timing: Yosys
`synth_ice40` + nextpnr-ice40, HX8K CT256, through
`rtl/timing_wrapper.sv` (LFSR-driven inputs, outputs reduced to 1 bit,
because the ports outnumber the pins; wrapper logic is included, so
treat MHz as an estimate, and it moves a few MHz between seeds).

| Version | Values/clock | Cells (generic) | iCE40 LC | Max clock (MHz) | Values/sec |
| --- | ---: | ---: | ---: | ---: | ---: |
| Simple | 1 | 815 | 305 | ~71 | ~71M |
| Pipelined | 1 | 1347 | 501 | ~71 | ~71M sustained |
| Four lanes | 4 | 2025 | 580 | ~33 | ~133M |

Honest reading: pipelining did not raise Fmax here because the 64-bit
accumulate adder is the critical path in both versions; what it buys is
no stall between batches. Four lanes halves Fmax (compare + tree +
accumulate in one cycle) but still wins ~1.9× on throughput. Next step
would be pipelining the x4 tree, or narrowing the accumulator adder.

## Testing

Python model is the reference; cocotb drives random batches with random
stalls on both handshakes and compares sum/count/overflow.

```sh
pip install cocotb          # 2.x needs Verilator >= 5.036;
                            # cocotb 1.9.2 works with older Verilator
cd tb && make               # simple variant
make VARIANT=pipe           # or x4
make VARIANT=x4 SMALL=1 TEST=overflow
FILTER_SUM_SEED=42 make     # different random seed
cd .. && ./run_all.sh       # everything: 3 variants, overflow, seeds
./synth.sh                  # cell counts + iCE40 timing
```

Coverage: 300 random batches per run (lengths 0–33, so x4 partial beats
included), threshold equality (must not count), INT32 max/min, empty
batch, reset mid-batch then a clean batch, result stability under
backpressure, and overflow with `W=8, SUM_W=10` (x4: `SUM_W=12`),
including wrap value, sticky flag, and flag cleared next batch.
Seeds 1, 2, 3, 42 pass on all variants. Mutation check: changing
`>` to `>=` fails 3 of 4 tests, as it should.

## Bugs found while building

1. **Testbench lost beats.** The guide's driver counted a beat as sent
   when it drove `in_valid` on the falling edge, then could drop
   `in_valid` before the rising edge that actually consumes it. Random
   tests failed with partial sums. Fix: sample handshakes just before
   the rising edge. The RTL was fine; the judge was wrong.
2. **Width warnings are errors** under Verilator `-Wall`: ternary and
   3-bit `kept_count` additions needed explicit zero-extension.
3. **cocotb/Verilator version pairing**: cocotb 2.1 refuses
   Verilator 5.020 (Ubuntu 24.04). Tests are written to run on both
   cocotb 1.9 and 2.x (`unit=`/`units=`, signed value access).

## Limitations

- Threshold must stay steady during a batch (compared combinationally
  in simple/x4, at stage-1 capture in pipe).
- Count wraps silently at `2^CNT_W`; only sum overflow is flagged.
- Simple and x4 stall input while a result waits.
- No formal verification yet; assertions cover output stability only.
- Timing is an iCE40 estimate through a wrapper, not a board result.
