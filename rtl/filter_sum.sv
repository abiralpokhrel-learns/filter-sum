// Filter-and-sum accelerator, simple version (1 value/clock).
// Computes SELECT SUM(x), COUNT(*) WHERE x > threshold over a batch.
// Empty batch: one transfer with in_keep=0, in_last=1.
// Input stalls while a result waits (in_ready = !out_valid).
`default_nettype none
module filter_sum #(
    parameter int W = 32,
    parameter int SUM_W = 64,   // SUM_W >= W
    parameter int CNT_W = 32
) (
    input  logic clk,
    input  logic rst_n,
    input  logic [W-1:0] threshold,
    input  logic in_valid,
    input  logic in_keep,
    input  logic in_last,
    input  logic [W-1:0] in_data,
    output logic in_ready,
    output logic out_valid,
    input  logic out_ready,
    output logic [SUM_W-1:0] out_sum,
    output logic [CNT_W-1:0] out_count,
    output logic out_overflow
);
    logic take, add_ovf;
    logic [SUM_W-1:0] ext, next_sum;

    assign in_ready = !out_valid;
    assign take     = in_keep && ($signed(in_data) > $signed(threshold));
    assign ext      = {{(SUM_W-W){in_data[W-1]}}, in_data};
    assign next_sum = out_sum + ext;
    assign add_ovf  = (out_sum[SUM_W-1] == ext[SUM_W-1]) &&
                      (next_sum[SUM_W-1] != out_sum[SUM_W-1]);

    always_ff @(posedge clk) begin
        if (!rst_n || (out_valid && out_ready)) begin
            out_valid    <= 1'b0;
            out_sum      <= '0;
            out_count    <= '0;
            out_overflow <= 1'b0;
        end else if (in_valid && in_ready) begin
            if (take) begin
                out_sum   <= next_sum;
                out_count <= out_count + 1'b1;
                if (add_ovf) out_overflow <= 1'b1;
            end
            if (in_last) out_valid <= 1'b1;
        end
    end

    // Result must stay stable while waiting for out_ready.
`ifdef VERILATOR
    assert property (@(posedge clk) disable iff (!rst_n)
        (out_valid && !out_ready) |=> out_valid && $stable(out_sum)
            && $stable(out_count) && $stable(out_overflow));
`endif
endmodule
`default_nettype wire
