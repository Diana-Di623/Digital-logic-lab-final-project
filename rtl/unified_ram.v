`timescale 1ns / 1ps
`default_nettype none
// Von Neumann unified memory: one 64 KiB BRAM holding both instructions
// and data.  Port A is the instruction-fetch port (negedge clk, address =
// pc); port B is the data port (negedge clk, byte-enabled read/write).
module unified_ram #(
    parameter INIT_FILE = ""
) (
    input  wire        clka,
    input  wire [13:0] addra,
    output reg  [31:0] douta,
    input  wire        clkb,
    input  wire [13:0] addrb,
    input  wire [3:0]  web,
    input  wire [31:0] dinb,
    input  wire [2:0]  memop,      // 000/001/010/100/101（sb/sh/sw/lb/lh…）
    input  wire [1:0]  byte_off,   // 原始字节地址低 2 位（用于读写对齐）
    output wire [31:0] doutb       // 已按 memop 做符号/零扩展
);
    reg [31:0] mem [0:16383];
    integer i;
    initial begin
        for (i = 0; i < 16384; i = i + 1) mem[i] = 32'd0;
        if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
    end

    always @(posedge clka)
        douta <= mem[addra];

    // 写数据按 memop 复制到各字节车道（与 lab10 的 RAM_128KiB_pipe 一致）
    wire [31:0] dina = (memop[1:0] == 2'b00) ? {4{dinb[7:0]}} :
                       (memop[1:0] == 2'b10) ? dinb :
                                               {2{dinb[15:0]}};

    reg [31:0] doutb_r;
    always @(posedge clkb) begin
        if (web[0]) mem[addrb][7:0]   <= dina[7:0];
        if (web[1]) mem[addrb][15:8]  <= dina[15:8];
        if (web[2]) mem[addrb][23:16] <= dina[23:16];
        if (web[3]) mem[addrb][31:24] <= dina[31:24];
        doutb_r <= mem[addrb];
    end

    // 读回按 memop 做符号/零扩展
    wire [15:0] wordout = byte_off[1] ? doutb_r[31:16] : doutb_r[15:0];
    wire [7:0]  byteout = byte_off[1] ? (byte_off[0] ? doutb_r[31:24] : doutb_r[23:16])
                                      : (byte_off[0] ? doutb_r[15:8]  : doutb_r[7:0]);

    assign doutb = (memop == 3'b000) ? {{24{byteout[7]}}, byteout} :   // lb
                   (memop == 3'b001) ? {{16{wordout[15]}}, wordout} :  // lh
                   (memop == 3'b100) ? {24'b0, byteout} :              // lbu
                   (memop == 3'b101) ? {16'b0, wordout} :              // lhu
                                       doutb_r;                        // lw
endmodule

`default_nettype wire
