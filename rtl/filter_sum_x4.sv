// Filter-and-sum accelerator, four lanes (4 values/clock).
// in_data packs 4 signed W-bit lanes, lane 0 in the low bits.
// in_keep[i]=0 drops lane i (partial final beat, empty batch = keep 0000).
// Lanes filter separately, then an adder tree: two pairs, then pair totals.
// Intermediate sums are widened (W+1, then W+2) so they cannot overflow.
`default_nettype none
module filter_sum_x4 #(
    parameter int W = 32,
    parameter int SUM_W = 64,
    parameter int CNT_W = 32
) (
    input  logic clk,
    input  logic rst_n,
    input  logic [W-1:0] threshold,
    input  logic in_valid,
    input  logic [3:0] in_keep,
    input  logic in_last,
    input  logic [4*W-1:0] in_data,
    output logic in_ready,
    output logic out_valid,
    input  logic out_ready,
    output logic [SUM_W-1:0] out_sum,
    output logic [CNT_W-1:0] out_count,
    output logic out_overflow
);
    logic signed [W:0]   lane [4];      // kept value or 0, widened
    logic signed [W+1:0] pair0, pair1;  // W+2 bits: sum of two lanes
    logic signed [W+2:0] total;         // W+3 bits: sum of four lanes
    logic [2:0] kept_count;
    logic [SUM_W-1:0] ext, next_sum;
    logic add_ovf;

    always_comb begin
        kept_count = '0;
        for (int i = 0; i < 4; i++) begin
            if (in_keep[i] &&
                ($signed(in_data[i*W +: W]) > $signed(threshold))) begin
                lane[i] = {in_data[i*W + W - 1], in_data[i*W +: W]};
                kept_count = kept_count + 1'b1;
            end else begin
                lane[i] = '0;
            end
        end
    end

    assign pair0 = lane[0] + lane[1];
    assign pair1 = lane[2] + lane[3];
    assign total = pair0 + pair1;
    assign ext   = {{(SUM_W-W-3){total[W+2]}}, total};
    assign next_sum = out_sum + ext;
    assign add_ovf  = (out_sum[SUM_W-1] == ext[SUM_W-1]) &&
                      (next_sum[SUM_W-1] != out_sum[SUM_W-1]);
    assign in_ready = !out_valid;

    always_ff @(posedge clk) begin
        if (!rst_n || (out_valid && out_ready)) begin
            out_valid <= 1'b0; out_sum <= '0; out_count <= '0;
            out_overflow <= 1'b0;
        end else if (in_valid && in_ready) begin
            out_sum   <= next_sum;
            out_count <= out_count + {{(CNT_W-3){1'b0}}, kept_count};
            if (add_ovf) out_overflow <= 1'b1;
            if (in_last) out_valid <= 1'b1;
        end
    end

`ifdef VERILATOR
    assert property (@(posedge clk) disable iff (!rst_n)
        (out_valid && !out_ready) |=> out_valid && $stable(out_sum)
            && $stable(out_count) && $stable(out_overflow));
`endif
endmodule
`default_nettype wire
