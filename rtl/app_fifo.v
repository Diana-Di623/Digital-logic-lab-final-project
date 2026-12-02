`timescale 1ns / 1ps
`default_nettype none
//==========================================================================
// app_fifo.v —— CPU 写字符缓冲（512 槽）
//
// CPU 每次 store 0x00200000 入队一个字节；editor 空闲时出队处理。
// 为什么需要：editor 插入一个字符要跑全量 rebuild（~6300 拍），
// CPU 连续 printf 时如果直连 app_we，绝大多数字符会被丢掉。
// 512 槽 ≈ 一次输出 4 行满屏，够 shell 用；`free` 可以给 CPU 轮询（0x00200004）。
//==========================================================================
module app_fifo #(
    parameter DEPTH = 512
) (
    input  wire       clk,
    input  wire       rst,
    // CPU 侧：写入
    input  wire       wr_en,
    input  wire [19:0] wr_data,
    // editor 侧：弹出
    input  wire       rd_en,
    output wire [19:0] rd_data,
    output wire       valid,
    output wire       full,
    output wire [9:0] free
);
    localparam AW = 9;   // 512 -> 9 位指针

    reg [19:0] kbuf [0:DEPTH-1];
    reg [AW:0] wr, rd;            // 10 位：9 位索引 + 1 位回绕（512 深）
    integer i;

    wire [AW:0] used = wr - rd;          // 10 位差值（0..512）

    assign valid   = (wr != rd);
    assign full    = (wr[AW] != rd[AW]) && (wr[AW-1:0] == rd[AW-1:0]);
    assign rd_data = kbuf[rd[AW-1:0]];
    assign free    = DEPTH - used;

    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < DEPTH; i = i + 1) kbuf[i] <= 20'd0;
            wr <= 0;
            rd <= 0;
        end else begin
            if (wr_en && !full) begin
                kbuf[wr[AW-1:0]] <= wr_data;
                wr <= wr + 1'b1;
            end
            if (rd_en && (wr != rd)) begin
                rd <= rd + 1'b1;
            end
        end
    end
endmodule

`default_nettype wire
