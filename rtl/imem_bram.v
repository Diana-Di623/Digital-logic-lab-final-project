`timescale 1ns / 1ps
//==========================================================================
// imem_bram.v —— 1K x 32 可写指令存储器（v4 串口下载程序的前提）
//
// 为什么换掉 lab10 的 imem_rom：
//   原 imem_rom 是 (* rom_style="distributed" *) 的只读**异步** ROM，
//   没有写口，UART 下载不了程序；换成 BRAM 后是**同步读**，取指晚一拍，
//   所以 lab10_cpu.v 的 IF 级也一起改了（见那里的 pc_q 注释）。
//
// 接法（DESIGN_imem_bram.md 方案 A1，单时钟域）：
//   CPU 侧：raddr 同步读，rdata 下一拍有效
//   UART 侧：halt 时写（we 由上层用 uart_iwe & uart_halt 生成）
//==========================================================================
module imem_bram #(
    parameter INIT_FILE = ""
) (
    input  wire        clk,
    // CPU 读口
    input  wire [9:0]  raddr,
    output reg  [31:0] rdata,
    // UART 写口
    input  wire [9:0]  waddr,
    input  wire [31:0] wdata,
    input  wire        we
);

    reg [31:0] mem [0:1023];

    initial begin
        if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
    end

    always @(posedge clk) begin
        if (we) mem[waddr] <= wdata;
        rdata <= mem[raddr];
    end

endmodule
