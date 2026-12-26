"""Cocotb tests for all filter_sum variants (simple / pipe / x4).

Variant is detected from in_data width: W bits = 1 lane, 4*W = 4 lanes.
W is inferred from threshold width. Seed via FILTER_SUM_SEED env.
"""
import os
import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, Timer

def signed(sig):
    v = sig.value
    return v.to_signed() if hasattr(v, "to_signed") else v.signed_integer


def make_clock(dut):
    try:
        return Clock(dut.clk, 10, unit="ns")   # cocotb 2.x
    except TypeError:
        return Clock(dut.clk, 10, units="ns")  # cocotb 1.9


def timer_ns(n):
    try:
        return Timer(n, unit="ns")
    except TypeError:
        return Timer(n, units="ns")


SEED = int(os.environ.get("FILTER_SUM_SEED", "1"))
random.seed(SEED)


def lanes(dut):
    return len(dut.in_data) // len(dut.threshold)


def model(values, thr):
    kept = [v for v in values if v > thr]
    return sum(kept), len(kept)


async def reset(dut):
    dut.rst_n.value = 0
    dut.in_valid.value = 0
    dut.out_ready.value = 0
    dut.in_keep.value = 0
    dut.in_last.value = 0
    dut.in_data.value = 0
    dut.threshold.value = 0
    for _ in range(3):
        await FallingEdge(dut.clk)
    dut.rst_n.value = 1
    await FallingEdge(dut.clk)


def pack(dut, chunk):
    """chunk: list of values or None padding. Returns (data, keep)."""
    w = len(dut.threshold)
    n = lanes(dut)
    data, keep = 0, 0
    for i in range(n):
        v = chunk[i] if i < len(chunk) else None
        if v is not None:
            data |= (v & ((1 << w) - 1)) << (i * w)
            keep |= 1 << i
    return data, keep


async def run_batch(dut, values, thr, stall=True):
    dut.threshold.value = thr & ((1 << len(dut.threshold)) - 1)
    n = lanes(dut)
    beats = [values[i:i + n] for i in range(0, len(values), n)] or [[]]
    i = 0
    for _ in range(5000):
        await FallingEdge(dut.clk)
        valid = i < len(beats) and (random.random() < 0.7 if stall else True)
        ready = random.random() < 0.5 if stall else True
        dut.in_valid.value = int(valid)
        dut.out_ready.value = int(ready)
        if valid:
            data, keep = pack(dut, beats[i])
            dut.in_data.value = data
            dut.in_keep.value = keep
            dut.in_last.value = int(i == len(beats) - 1)
        # Sample handshakes just before the rising edge that consumes them.
        # (Counting a beat at drive time loses it if valid drops next cycle.)
        await timer_ns(4)
        if ready and int(dut.out_valid.value):
            result = (signed(dut.out_sum), int(dut.out_count.value),
                      int(dut.out_overflow.value))
            await FallingEdge(dut.clk)
            dut.in_valid.value = 0
            dut.out_ready.value = 0
            return result
        if valid and int(dut.in_ready.value):
            i += 1
    raise AssertionError("no result (timeout)")


async def check(dut, values, thr, stall=True):
    got = await run_batch(dut, values, thr, stall)
    exp_sum, exp_cnt = model(values, thr)
    assert got == (exp_sum, exp_cnt, 0), \
        f"values={values} thr={thr}: got {got}, want {(exp_sum, exp_cnt, 0)}"


@cocotb.test()
async def random_batches(dut):
    cocotb.start_soon(make_clock(dut).start())
    await reset(dut)
    for _ in range(300):
        thr = random.randint(-100, 100)
        values = [random.randint(-200, 200)
                  for _ in range(random.randint(0, 33))]
        await check(dut, values, thr)


@cocotb.test()
async def edge_cases(dut):
    cocotb.start_soon(make_clock(dut).start())
    await reset(dut)
    w = len(dut.threshold)
    hi, lo = (1 << (w - 1)) - 1, -(1 << (w - 1))
    await check(dut, [], 0)                      # empty batch
    await check(dut, [5, 5, 5], 5)               # equal: must not count
    await check(dut, [6], 5)
    await check(dut, [hi, lo, hi - 1, lo + 1, 0, -1, 1], -1)
    await check(dut, [hi], hi)                   # nothing above max
    await check(dut, [lo, lo + 1], lo)           # only lo+1 counts
    await check(dut, [-5, -4, -3], -4)           # negatives
    await check(dut, list(range(-10, 30)), 7, stall=False)
    # back to back batches, no stalls
    for thr in (-3, 0, 10):
        await check(dut, [thr - 1, thr, thr + 1, thr + 2], thr, stall=False)


@cocotb.test()
async def reset_mid_batch(dut):
    cocotb.start_soon(make_clock(dut).start())
    await reset(dut)
    dut.threshold.value = 0
    # send two beats of a batch, then reset before in_last
    for v in (10, 20):
        await FallingEdge(dut.clk)
        data, keep = pack(dut, [v])
        dut.in_data.value, dut.in_keep.value = data, keep
        dut.in_last.value, dut.in_valid.value = 0, 1
    await FallingEdge(dut.clk)
    dut.in_valid.value = 0
    await reset(dut)
    assert int(dut.out_valid.value) == 0
    await check(dut, [1, 2, 3], 1)               # clean batch after reset
    await check(dut, [], 0)


@cocotb.test()
async def result_stable_under_backpressure(dut):
    cocotb.start_soon(make_clock(dut).start())
    await reset(dut)
    dut.threshold.value = 0
    data, keep = pack(dut, [7, 8, 9][:lanes(dut)])
    await FallingEdge(dut.clk)
    dut.in_data.value, dut.in_keep.value = data, keep
    dut.in_last.value, dut.in_valid.value = 1, 1
    dut.out_ready.value = 0
    for _ in range(50):
        await FallingEdge(dut.clk)
        dut.in_valid.value = 0
        if int(dut.out_valid.value):
            break
    assert int(dut.out_valid.value) == 1
    snap = (signed(dut.out_sum), int(dut.out_count.value),
            int(dut.out_overflow.value))
    for _ in range(10):                          # hold out_ready low
        await FallingEdge(dut.clk)
        assert int(dut.out_valid.value) == 1
        assert (signed(dut.out_sum), int(dut.out_count.value),
                int(dut.out_overflow.value)) == snap
    dut.out_ready.value = 1
    await FallingEdge(dut.clk)
    await FallingEdge(dut.clk)
    assert int(dut.out_valid.value) == 0
