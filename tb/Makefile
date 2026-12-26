# Usage:
#   make                      simple variant, full test suite
#   make VARIANT=pipe         pipelined variant
#   make VARIANT=x4           four-lane variant
#   make SMALL=1 TEST=overflow  small SUM_W overflow test (any VARIANT)
#   FILTER_SUM_SEED=7 make    different random seed
SIM ?= verilator
TOPLEVEL_LANG = verilog
VARIANT ?= simple
TEST ?= main
SMALL ?= 0

ifeq ($(VARIANT),simple)
  TOP = filter_sum
else ifeq ($(VARIANT),pipe)
  TOP = filter_sum_pipe
else ifeq ($(VARIANT),x4)
  TOP = filter_sum_x4
else
  $(error VARIANT must be simple, pipe or x4)
endif

VERILOG_SOURCES = $(PWD)/../rtl/$(TOP).sv
COCOTB_TOPLEVEL = $(TOP)
TOPLEVEL = $(TOP)
ifeq ($(TEST),overflow)
  COCOTB_TEST_MODULES = test_overflow
  MODULE = test_overflow
else
  COCOTB_TEST_MODULES = test_filter_sum
  MODULE = test_filter_sum
endif

EXTRA_ARGS += --assert --trace -Wall
ifeq ($(SMALL),1)
  ifeq ($(VARIANT),x4)
    EXTRA_ARGS += -GW=8 -GSUM_W=12 -GCNT_W=8
  else
    EXTRA_ARGS += -GW=8 -GSUM_W=10 -GCNT_W=8
  endif
endif
SIM_BUILD = sim_build_$(VARIANT)_$(TEST)_$(SMALL)

include $(shell cocotb-config --makefiles)/Makefile.sim
