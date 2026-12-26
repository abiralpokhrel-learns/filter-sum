"""Overflow test: build with small SUM_W (see Makefile SMALL=1).
simple/pipe: W=8 SUM_W=10 (range -512..511). x4: W=8 SUM_W=12.
Sum wraps modulo 2**SUM_W and out_overflow sticks for the batch.
"""
import cocotb
from test_filter_sum import make_clock, reset, run_batch


@cocotb.test()
async def overflow_flag(dut):
    cocotb.start_soon(make_clock(dut).start())
    await reset(dut)
    sum_w = len(dut.out_sum)
    limit = 1 << (sum_w - 1)
    # 127 repeated enough times to pass the positive limit
    n = limit // 127 + 2
    got_sum, got_cnt, got_ovf = await run_batch(dut, [127] * n, 0,
                                                stall=False)
    raw = 127 * n
    wrapped = ((raw + limit) % (2 * limit)) - limit
    assert got_cnt == n, (got_cnt, n)
    assert got_sum == wrapped, (got_sum, wrapped)
    assert got_ovf == 1, "overflow flag not set"
    # next batch starts clean: flag cleared, small sum exact
    got = await run_batch(dut, [3, 4], 0, stall=False)
    assert got == (7, 2, 0), got
    # no overflow just under the limit
    m = (limit - 1) // 127
    got_sum, got_cnt, got_ovf = await run_batch(dut, [127] * m, 0,
                                                stall=False)
    assert (got_sum, got_cnt, got_ovf) == (127 * m, m, 0)
