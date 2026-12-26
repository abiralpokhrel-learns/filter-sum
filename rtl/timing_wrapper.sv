// Timing-estimate wrapper: ports far outnumber FPGA pins, so inputs are
// driven from an internal LFSR and outputs reduced to one bit.
// Select variant with -DVARIANT_PIPE or -DVARIANT_X4 (default simple).
`default_nettype none
module timing_wrapper (
    input  logic clk,
    input  logic rst_n,
    output logic out_bit
);
    logic [127:0] lfsr;
    always_ff @(posedge clk) begin
        if (!rst_n) lfsr <= 128'h1;
        else lfsr <= {lfsr[126:0], lfsr[127] ^ lfsr[125] ^ lfsr[100]};
    end

    logic in_ready, out_valid, out_overflow;
    logic [63:0] out_sum;
    logic [31:0] out_count;

`ifdef VARIANT_X4
    filter_sum_x4 dut (
        .clk(clk), .rst_n(rst_n), .threshold(lfsr[31:0]),
        .in_valid(lfsr[32]), .in_keep(lfsr[36:33]),
        .in_last(lfsr[37]), .in_data(lfsr),
        .in_ready(in_ready), .out_valid(out_valid), .out_ready(1'b1),
        .out_sum(out_sum), .out_count(out_count),
        .out_overflow(out_overflow));
`elsif VARIANT_PIPE
    filter_sum_pipe dut (
        .clk(clk), .rst_n(rst_n), .threshold(lfsr[31:0]),
        .in_valid(lfsr[32]), .in_keep(lfsr[33]),
        .in_last(lfsr[34]), .in_data(lfsr[95:64]),
        .in_ready(in_ready), .out_valid(out_valid), .out_ready(1'b1),
        .out_sum(out_sum), .out_count(out_count),
        .out_overflow(out_overflow));
`else
    filter_sum dut (
        .clk(clk), .rst_n(rst_n), .threshold(lfsr[31:0]),
        .in_valid(lfsr[32]), .in_keep(lfsr[33]),
        .in_last(lfsr[34]), .in_data(lfsr[95:64]),
        .in_ready(in_ready), .out_valid(out_valid), .out_ready(1'b1),
        .out_sum(out_sum), .out_count(out_count),
        .out_overflow(out_overflow));
`endif

    always_ff @(posedge clk)
        out_bit <= ^out_sum ^ ^out_count ^ out_valid ^ out_overflow
                   ^ in_ready;
endmodule
`default_nettype wire
