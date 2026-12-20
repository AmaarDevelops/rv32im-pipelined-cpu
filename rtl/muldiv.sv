`timescale 1ns/1ps

module muldiv (
    input  logic [31:0] a,
    input  logic [31:0] b,
    input  logic [2:0]  funct3,
    output logic [31:0] result
);

    logic signed [63:0] a64s, b64s, b64pos;
    logic [63:0]        a64u, b64u;
    logic signed [63:0] mul_ss, mul_su;
    logic [63:0]        mul_uu;

    assign a64s = {{32{a[31]}}, a};
    assign b64s = {{32{b[31]}}, b};
    assign a64u = {32'b0, a};
    assign b64u = {32'b0, b};
    assign b64pos = $signed({32'b0, b});

    assign mul_ss = a64s * b64s;
    assign mul_su = a64s * b64pos;
    assign mul_uu = a64u * b64u;

    // Extract slices outside always_comb (Icarus workaround)
    logic [31:0] mul_ss_lo, mul_ss_hi, mul_su_hi, mul_uu_hi;
    assign mul_ss_lo = mul_ss[31:0];
    assign mul_ss_hi = mul_ss[63:32];
    assign mul_su_hi = mul_su[63:32];
    assign mul_uu_hi = mul_uu[63:32];

    logic signed [31:0] sa, sb;
    logic [31:0] div_q, div_r, divu_q, divu_r;

    always_comb begin
        sa = $signed(a);
        sb = $signed(b);

        if (b == 32'd0) begin
            div_q = 32'hFFFFFFFF;
            div_r = a;
        end else if (a == 32'h80000000 && b == 32'hFFFFFFFF) begin
            div_q = 32'h80000000;
            div_r = 32'd0;
        end else begin
            div_q = sa / sb;
            div_r = sa % sb;
        end

        divu_q = (b == 32'd0) ? 32'hFFFFFFFF : (a / b);
        divu_r = (b == 32'd0) ? a : (a % b);
    end

    always_comb begin
        case (funct3)
            3'b000: result = mul_ss_lo;
            3'b001: result = mul_ss_hi;
            3'b010: result = mul_su_hi;
            3'b011: result = mul_uu_hi;
            3'b100: result = div_q;
            3'b101: result = divu_q;
            3'b110: result = div_r;
            3'b111: result = divu_r;
            default: result = 32'd0;
        endcase
    end

endmodule
