// Filter-and-sum accelerator, pipelined version (1 value/clock sustained).
// Stage 1 registers the sign-extended value and the compare result.
// Stage 2 accumulates. Accumulator is separate from the output register,
// so the next batch can accumulate while a result waits; only a last beat
// stalls when the output register is occupied and not being drained.
`default_nettype none
module filter_sum_pipe #(
    parameter int W = 32,
    parameter int SUM_W = 64,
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
    // Stage 1 registers
    logic s1_valid, s1_take, s1_last;
    logic [SUM_W-1:0] s1_ext;

    // Accumulator
    logic [SUM_W-1:0] acc_sum, acc_next;
    logic [CNT_W-1:0] acc_count;
    logic acc_ovf, add_ovf;

    logic s1_fire;  // stage1 beat moves into accumulator this cycle
    assign s1_fire = s1_valid &&
                     !(s1_last && out_valid && !out_ready);
    assign in_ready = !s1_valid || s1_fire;

    assign acc_next = acc_sum + s1_ext;
    assign add_ovf  = (acc_sum[SUM_W-1] == s1_ext[SUM_W-1]) &&
                      (acc_next[SUM_W-1] != acc_sum[SUM_W-1]);

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            s1_valid <= 1'b0; s1_take <= 1'b0; s1_last <= 1'b0; s1_ext <= '0;
            acc_sum <= '0; acc_count <= '0; acc_ovf <= 1'b0;
            out_valid <= 1'b0; out_sum <= '0; out_count <= '0;
            out_overflow <= 1'b0;
        end else begin
            // Stage 1 load / drain
            if (in_valid && in_ready) begin
                s1_valid <= 1'b1;
                s1_take  <= in_keep &&
                            ($signed(in_data) > $signed(threshold));
                s1_last  <= in_last;
                s1_ext   <= {{(SUM_W-W){in_data[W-1]}}, in_data};
            end else if (s1_fire) begin
                s1_valid <= 1'b0;
            end

            // Output drain (a last beat below may refill same cycle)
            if (out_valid && out_ready) out_valid <= 1'b0;

            // Stage 2 accumulate
            if (s1_fire) begin
                if (s1_last) begin
                    out_valid    <= 1'b1;
                    out_sum      <= s1_take ? acc_next : acc_sum;
                    out_count    <= acc_count + {{(CNT_W-1){1'b0}}, s1_take};
                    out_overflow <= acc_ovf || (s1_take && add_ovf);
                    acc_sum <= '0; acc_count <= '0; acc_ovf <= 1'b0;
                end else if (s1_take) begin
                    acc_sum   <= acc_next;
                    acc_count <= acc_count + 1'b1;
                    if (add_ovf) acc_ovf <= 1'b1;
                end
            end
        end
    end

`ifdef VERILATOR
    assert property (@(posedge clk) disable iff (!rst_n)
        (out_valid && !out_ready) |=> out_valid && $stable(out_sum)
            && $stable(out_count) && $stable(out_overflow));
`endif
endmodule
`default_nettype wire
