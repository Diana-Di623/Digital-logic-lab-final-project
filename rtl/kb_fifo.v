`timescale 1ns / 1ps
`default_nettype none
//==========================================================================
// kb_fifo.v —— 键盘循环缓冲（16 槽，v4）
//
//   PS/2 侧：key_valid 时把键写进 buf[tail]
//             普通字符 -> ASCII；方向键等 -> 0x80 | special
//   CPU 侧 ：rd_en 时弹出 buf[head]（读口组合返回当前队首）
//   empty  = (head == tail)
//==========================================================================
module kb_fifo (
    input  wire       clk,
    input  wire       rst,
    input  wire       clear,      // 清空（MMIO 0x003+0x1C）
    // PS/2 -> 缓冲
    input  wire       key_valid,
    input  wire [7:0] ascii,
    input  wire [3:0] special,
    // CPU -> 缓冲
    input  wire       rd_en,
    output wire [7:0] rd_data,
    output wire       is_empty,
    output wire       is_full
);
    reg [7:0] kbbuf [0:15];
    reg [4:0] tail;     // 键盘写
    reg [4:0] head;     // CPU 读

    // 标准满判断：写指针比读指针多绕一圈（16 深 ⇒ 5 位指针，最高位是回绕位）
    wire full = (tail[4] != head[4]) && (tail[3:0] == head[3:0]);

    integer i;
    always @(posedge clk) begin
        if (rst || clear) begin
            for (i = 0; i < 16; i = i + 1) kbbuf[i] <= 8'd0;
            tail <= 5'd0;
            head <= 5'd0;
        end else begin
            if (key_valid && !full) begin
                kbbuf[tail[3:0]] <= (special != 4'd0) ? (8'h80 | {4'd0, special}) : ascii;
                tail <= tail + 5'd1;
            end
            if (rd_en && (head != tail)) begin
                head <= head + 5'd1;
            end
        end
    end

    assign rd_data = kbbuf[head[3:0]];
    assign is_empty = (head == tail);
    assign is_full  = full;

endmodule

`default_nettype wire
