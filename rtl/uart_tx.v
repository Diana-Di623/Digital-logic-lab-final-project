`timescale 1ns / 1ps
`default_nettype none
//==========================================================================
// uart_tx.v —— UART 发送（8 数据位 + 奇校验 + 1 停止位，115200 @ 25MHz）
//   帧：起始(0) D0..D7 奇校验 停止(1)
//   217 周期/位（25MHz / 115200 ≈ 217）
//==========================================================================
module uart_tx #(
    parameter integer CLKS_PER_BIT = 217
) (
    input  wire        clk,
    input  wire        rst,
    input  wire [7:0]  tx_data,
    input  wire        tx_start,     // 1 拍脉冲
    output reg         tx_line,      // 串行输出（空闲高）
    output reg         tx_busy
);
    localparam S_IDLE  = 3'd0;
    localparam S_START = 3'd1;
    localparam S_DATA  = 3'd2;
    localparam S_PAR   = 3'd3;
    localparam S_STOP  = 3'd4;

    reg [2:0]  st;
    reg [15:0] cnt;
    reg [2:0]  bit_i;
    reg [7:0]  sh;

    wire [7:0] parity = ^sh ? 8'h00 : 8'h01;   // 奇校验：1 的个数为奇数
    always @(posedge clk) begin
        if (rst) begin
            st <= S_IDLE; cnt <= 0; bit_i <= 0; sh <= 0;
            tx_line <= 1'b1; tx_busy <= 1'b0;
        end else begin
            case (st)
                S_IDLE: begin
                    tx_line <= 1'b1; tx_busy <= 1'b0;
                    if (tx_start) begin
                        sh <= tx_data; cnt <= 0; bit_i <= 0;
                        tx_line <= 1'b0;      // 起始位
                        tx_busy <= 1'b1;
                        st <= S_START;
                    end
                end
                S_START: begin
                    if (cnt == CLKS_PER_BIT - 1) begin
                        cnt <= 0; st <= S_DATA;
                        tx_line <= sh[0]; bit_i <= 3'd0;
                    end else cnt <= cnt + 16'd1;
                end
                S_DATA: begin
                    if (cnt == CLKS_PER_BIT - 1) begin
                        cnt <= 0;
                        if (bit_i == 3'd7) begin
                            st <= S_PAR;
                            tx_line <= parity[0];
                        end else begin
                            bit_i <= bit_i + 3'd1;
                            tx_line <= sh[bit_i + 3'd1];
                        end
                    end else cnt <= cnt + 16'd1;
                end
                S_PAR: begin
                    if (cnt == CLKS_PER_BIT - 1) begin
                        cnt <= 0; st <= S_STOP; tx_line <= 1'b1;
                    end else cnt <= cnt + 16'd1;
                end
                S_STOP: begin
                    if (cnt == CLKS_PER_BIT - 1) begin
                        cnt <= 0; st <= S_IDLE; tx_busy <= 1'b0;
                    end else cnt <= cnt + 16'd1;
                end
                default: st <= S_IDLE;
            endcase
        end
    end
endmodule

`default_nettype wire
