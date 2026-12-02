`timescale 1ns / 1ps
`default_nettype none
//==========================================================================
// uart_fifo.v -- 可配置深度 8 位 FIFO（环形缓冲，与 app_fifo 同风格）
//   默认 512 深：和 app_fifo 对齐，兜住 CPU 写显示的突发（否则 FIFO 满静默丢字符）
//==========================================================================
module uart_fifo #(
    parameter DEPTH = 512
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        wr_en,
    input  wire [7:0]  wr_data,
    input  wire        rd_en,
    output wire [7:0]  rd_data,
    output wire        is_empty,
    output wire        is_full
);
    localparam AW = 9;            // 512 -> 9 位索引
    reg [7:0] mem [0:DEPTH-1];
    reg [AW:0] wr_ptr, rd_ptr;    // 10 位：9 位索引 + 1 位回绕
    integer i;

    assign rd_data  = mem[rd_ptr[AW-1:0]];
    assign is_empty = (wr_ptr == rd_ptr);
    assign is_full  = (wr_ptr[AW] != rd_ptr[AW]) && (wr_ptr[AW-1:0] == rd_ptr[AW-1:0]);

    always @(posedge clk) begin
        if (rst) begin
            wr_ptr <= 10'd0;
            rd_ptr <= 10'd0;
            for (i = 0; i < DEPTH; i = i + 1) mem[i] <= 8'd0;
        end else begin
            if (wr_en && !is_full) begin
                mem[wr_ptr[AW-1:0]] <= wr_data;
                wr_ptr <= wr_ptr + 10'd1;
            end
            if (rd_en && !is_empty)
                rd_ptr <= rd_ptr + 10'd1;
        end
    end
endmodule

`default_nettype wire
