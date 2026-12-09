`timescale 1ns / 1ps
`default_nettype none

module rv32m(
    input  wire        clk,
    input  wire        rst,
    input  wire        start,
    input  wire        accept,
    input  wire [2:0]  op,
    input  wire [31:0] lhs,
    input  wire [31:0] rhs,
    output wire        done,
    output reg  [31:0] result
);
    localparam IDLE = 2'd0, RUN = 2'd1, FINISH = 2'd2, DONE = 2'd3;
    reg [1:0] state;
    reg [2:0] saved_op;
    reg [4:0] step;
    reg       negate_result, negate_rem;

    wire lhs_signed = (op == 3'b001 || op == 3'b010 ||
                       op == 3'b100 || op == 3'b110);
    wire rhs_signed = (op == 3'b001 || op == 3'b100 || op == 3'b110);
    wire lhs_neg = lhs_signed && lhs[31];
    wire rhs_neg = rhs_signed && rhs[31];
    wire [31:0] lhs_abs = lhs_neg ? -lhs : lhs;
    wire [31:0] rhs_abs = rhs_neg ? -rhs : rhs;

    reg [63:0] product, multiplicand;
    reg [31:0] multiplier;
    wire [63:0] signed_product = negate_result ? -product : product;

    reg [31:0] divisor, quotient, remainder;
    wire [32:0] shifted_rem = {remainder, quotient[31]};
    wire [32:0] div_difference = shifted_rem - {1'b0, divisor};
    wire div_bit = !div_difference[32];
    wire [31:0] signed_quotient = negate_result ? -quotient : quotient;
    wire [31:0] signed_rem = negate_rem ? -remainder : remainder;

    assign done = (state == DONE);

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            result <= 32'd0;
        end else begin
            case (state)
                IDLE: if (start) begin
                    saved_op <= op;
                    step <= 5'd0;
                    negate_result <= lhs_neg ^ rhs_neg;
                    negate_rem <= lhs_neg;
                    if (!op[2]) begin
                        product <= 64'd0;
                        multiplicand <= {32'd0, lhs_abs};
                        multiplier <= rhs_abs;
                        state <= RUN;
                    end else if (rhs == 32'd0) begin
                        // DIV/DIVU: all ones. REM/REMU: original dividend.
                        result <= op[1] ? lhs : 32'hFFFF_FFFF;
                        state <= DONE;
                    end else begin
                        divisor <= rhs_abs;
                        quotient <= lhs_abs;
                        remainder <= 32'd0;
                        state <= RUN;
                    end
                end
                RUN: begin
                    if (!saved_op[2]) begin
                        if (multiplier[0]) product <= product + multiplicand;
                        multiplicand <= multiplicand << 1;
                        multiplier <= multiplier >> 1;
                    end else begin
                        remainder <= div_bit ? div_difference[31:0] : shifted_rem[31:0];
                        quotient <= {quotient[30:0], div_bit};
                    end
                    if (step == 5'd31) state <= FINISH;
                    step <= step + 5'd1;
                end
                FINISH: begin
                    if (saved_op[2]) begin
                        result <= saved_op[1] ? signed_rem : signed_quotient;
                    end else begin
                        result <= (saved_op == 3'b000) ? signed_product[31:0]
                                                       : signed_product[63:32];
                    end
                    state <= DONE;
                end
                DONE: if (accept) state <= IDLE;
            endcase
        end
    end
endmodule

`default_nettype wire
