`timescale 1ns / 1ps
//==========================================================================
// unified_mem.v —— 冯诺依曼统一内存（v4）
//
// 指令和数据共享同一块 128 KiB RAM（32768 x 32），双口：
//   A 口：IF 取指（CPU 的 imemaddr，读）
//   B 口：数据读写（CPU 的 dmemaddr/dmemdata/memop/we）
//
// **CPU 和时序都不动**：
//   - 外部给 clk = ~cpu_clk（与 A2 取指接法一致，CPU 内部的下降沿技巧不变）
//   - A 口同步读，读出的指令在下一个 ~clk 上升沿有效（与 imem_bram 相同）
//   - B 口字节使能/符号扩展完全照抄 lab10 的 RAM_128KiB_pipe 公式
//
// 地址：字节地址 17 位（addr[16:0]），字地址 = addr[16:2]，字节偏移 = addr[1:0]。
// MMIO 不在这里：上层用 daddr[31:20] 译码，MMIO 地址不会进这块 RAM。
//==========================================================================
module unified_mem #(
    parameter INIT_FILE = ""
) (
    input  wire        clk,           // 接 ~cpu_clk
    // ---------------- IF 端口（只读） ----------------
    input  wire [16:0] iaddr,         // 字节地址
    output reg  [31:0] idata,         // 同步读
    // ---------------- 数据端口（读写） ----------------
    input  wire [16:0] daddr,         // 字节地址
    input  wire [31:0] din,
    input  wire [2:0]  memop,
    input  wire        we,
    output reg  [31:0] dout           // 已按 memop 做符号/零扩展
);

    reg [31:0] mem [0:32767];

    initial begin
        if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
    end

    //------------------------------------------------------------------
    // A 口：取指（同步读）
    //------------------------------------------------------------------
    always @(posedge clk) begin
        idata <= mem[iaddr[16:2]];
    end

    //------------------------------------------------------------------
    // B 口：数据写（字节使能）读（符号/零扩展）
    //   公式与 lab10_on_board.v 的 RAM_128KiB_pipe 一致
    //------------------------------------------------------------------
    reg  [3:0]  be;
    reg  [31:0] dina;
    reg  [31:0] doutb;

    always @(*) begin
        // 写入数据：字节操作把 8 位复制到 4 个字节，半字复制到 2 个半字，
        // 由 be 决定真正写哪几个字节
        dina = (memop[1:0] == 2'b00) ? {4{din[7:0]}} :
               (memop[1:0] == 2'b10) ? din :
                                       {2{din[15:0]}};
        if (!we) begin
            be = 4'b0000;
        end else begin
            case (memop)
                3'b000:  be = 4'b0001 << daddr[1:0];          // sb
                3'b001:  be = daddr[1] ? 4'b1100 : 4'b0011;   // sh
                3'b010:  be = 4'b1111;                        // sw
                default: be = 4'b0000;
            endcase
        end
    end

    always @(posedge clk) begin
        if (be[0]) mem[daddr[16:2]][7:0]  <= dina[7:0];
        if (be[1]) mem[daddr[16:2]][15:8] <= dina[15:8];
        if (be[2]) mem[daddr[16:2]][23:16]<= dina[23:16];
        if (be[3]) mem[daddr[16:2]][31:24]<= dina[31:24];
        doutb <= mem[daddr[16:2]];
    end

    wire [15:0] wordout = daddr[1] ? doutb[31:16] : doutb[15:0];
    wire [7:0]  byteout = daddr[1] ? (daddr[0] ? doutb[31:24] : doutb[23:16])
                                   : (daddr[0] ? doutb[15:8]  : doutb[7:0]);

    always @(*) begin
        case (memop)
            3'b000:  dout = {{24{byteout[7]}}, byteout};          // lb
            3'b001:  dout = {{16{wordout[15]}}, wordout};         // lh
            3'b010:  dout = doutb;                                // lw
            3'b100:  dout = {24'b0, byteout};                     // lbu
            3'b101:  dout = {16'b0, wordout};                     // lhu
            default: dout = doutb;
        endcase
    end

endmodule
