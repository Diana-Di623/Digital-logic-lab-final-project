`timescale 1ns / 1ps
`default_nettype none
//==========================================================================
// framebuffer.v —— 图形帧缓冲（320 x 240 x 12 位 RGB444）
//
// 和 text_stream 平行：text_stream 存字符，framebuffer 存像素。
// display.v 按 (h_addr/2, v_addr/2) 读它，放大 2 倍铺满 640x480。
//
// 资源：320*240 = 76800 个 12 位字 -> 约 26 个 RAMB36
//==========================================================================
module framebuffer #(
    parameter W = 320,
    parameter H = 240
) (
    input  wire        clk,
    // CPU 写口（MMIO）
    input  wire        we,
    input  wire [16:0] waddr,
    input  wire [11:0] wdata,
    // 显示读口（同步读 1 拍）
    input  wire [16:0] raddr,
    output reg  [11:0] rdata
);

    reg [11:0] mem [0:W*H-1];

    always @(posedge clk) begin
        if (we) mem[waddr] <= wdata;
        rdata <= mem[raddr];
    end

endmodule

`default_nettype wire
