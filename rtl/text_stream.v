`timescale 1ns / 1ps
`default_nettype none
//==========================================================================
// text_stream.v —— 文本流：线性字符数组（含 0x0D 回车符）
//
// 每个字 9 位：
//   [8]   = 权限位：1=可编辑（用户输入），0=只读（CPU 输出/提示符）
//   [7:0] = 字符
// 权限位跟着字符一起存、一起搬，不会错位。
//
// 深度由 DEPTH 参数决定（90 行 × 80 列 = 7200）。
//==========================================================================
module text_stream #(
    parameter DEPTH = 7200,
    parameter AW    = 13        // 7200 < 8192
) (
    input  wire          clk,
    input  wire          dclk,
    input  wire          we,
    input  wire [AW-1:0] waddr,
    input  wire [8:0]    wdata,
    input  wire [AW-1:0] raddr,
    output reg  [8:0]    rdata,
    input  wire [AW-1:0] daddr,
    output reg  [8:0]    ddata
);

    reg [8:0] mem [0:DEPTH-1];
    integer i;
    initial begin
        for (i = 0; i < DEPTH; i = i + 1)
            mem[i] = 9'h020;         // 空格，只读
        mem[0] = 9'h03E;             // 行首提示符 '>'（只读）
    end

    always @(posedge clk) begin
        if (we) mem[waddr] <= wdata;
    end

    // 两个读口：编辑侧（editor）+ 显示侧（渲染）
    always @(posedge clk) begin
        rdata <= mem[raddr];
    end

    always @(posedge dclk) begin
        ddata <= mem[daddr];
    end

endmodule

`default_nettype wire
