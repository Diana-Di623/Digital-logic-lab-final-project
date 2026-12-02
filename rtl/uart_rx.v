`timescale 1ns / 1ps
`default_nettype none
//==========================================================================
// uart_rx.v —— UART 接收（8 数据位 + 奇校验 + 1 停止位，115200 @ 25MHz）
//==========================================================================
module uart_rx #(
    parameter integer CLKS_PER_BIT = 217
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        rx_line,      // 串行输入（空闲高）
    output reg  [7:0]  rx_data,
    output reg         rx_valid      // 1 拍脉冲
);
    localparam S_IDLE  = 3'd0;
    localparam S_START = 3'd1;
    localparam S_DATA  = 3'd2;
    localparam S_PAR   = 3'd3;
    localparam S_STOP  = 3'd4;

    reg        rxs1, rxs2;
    wire       rxl = rxs2;    // 两级同步后的串口线
    always @(posedge clk) begin
        if (rst) begin rxs1 <= 1'b1; rxs2 <= 1'b1; end
        else begin rxs1 <= rx_line; rxs2 <= rxs1; end
    end

    reg [2:0]  st;
    reg [15:0] cnt;
    reg [2:0]  bit_i;
    reg [7:0]  sh;
    reg        par_err;

    always @(posedge clk) begin
        if (rst) begin
            st <= S_IDLE; cnt <= 0; bit_i <= 0; sh <= 0;
            rx_data <= 8'd0; rx_valid <= 1'b0; par_err <= 1'b0;
        end else begin
            rx_valid <= 1'b0;
            case (st)
                S_IDLE: begin
                    if (!rxl) begin              // 起始位沿
                        cnt <= 0; st <= S_START;
                    end
                end
                S_START: begin
                    if (cnt == CLKS_PER_BIT / 2 - 1) begin  // 中点采样
                        if (!rxl) begin cnt <= 0; st <= S_DATA; bit_i <= 3'd0; end
                        else st <= S_IDLE;                    // 假起始
                    end else cnt <= cnt + 16'd1;
                end
                S_DATA: begin
                    if (cnt == CLKS_PER_BIT - 1) begin
                        cnt <= 0;
                        sh[bit_i] <= rxl;
                        if (bit_i == 3'd7) st <= S_PAR;
                        else bit_i <= bit_i + 3'd1;
                    end else cnt <= cnt + 16'd1;
                end
                S_PAR: begin
                    if (cnt == CLKS_PER_BIT - 1) begin
                        cnt <= 0; st <= S_STOP;
                        // 奇校验：8 数据位 + 校验位 的异或应为 1（奇数个 1）
                        par_err <= ~(^{sh[7], sh[6], sh[5], sh[4], sh[3], sh[2], sh[1], sh[0], rxl});
                    end else cnt <= cnt + 16'd1;
                end
                S_STOP: begin
                    if (cnt == CLKS_PER_BIT - 1) begin
                        cnt <= 0; st <= S_IDLE;
                        if (rxl && !par_err) begin
                            rx_data  <= sh;
                            rx_valid <= 1'b1;
                        end
                    end else cnt <= cnt + 16'd1;
                end
                default: st <= S_IDLE;
            endcase
        end
    end
endmodule

`default_nettype wire
