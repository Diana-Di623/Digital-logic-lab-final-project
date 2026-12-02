`timescale 1ns / 1ps
`default_nettype none
//==========================================================================
// font_rom.v —— 字符点阵 ROM，4096 x 12bit
//
// 地址 = {ascii[7:0], row[3:0]}（256 字符 x 16 行）。
// 数据每行 12bit：高 3 位恒 0，低 9 位是点阵，**最左边那个点为 bit0**。
// 由 $readmemh 从 FONT_FILE 读入（默认 font.hex，由 tools/fix_font.py 生成）。
//==========================================================================
module font_rom #(
    parameter FONT_FILE = "font.hex"
) (
    input  wire        clk,
    input  wire [11:0] faddr,
    output reg  [11:0] fdata
);

    reg [11:0] mem [0:4095];

    initial $readmemh(FONT_FILE, mem);

    always @(posedge clk) begin
        fdata <= mem[faddr];
    end

endmodule

`default_nettype wire
