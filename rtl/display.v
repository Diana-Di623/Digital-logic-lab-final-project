`timescale 1ns / 1ps
`default_nettype none
//==========================================================================
// display.v —— 查表渲染（v3 架构）
//
// 每个像素：显示格 (cy,cx) -> 查 line_start/line_len -> 文本流索引 -> 字模。
// 光标和提示符都不是特殊逻辑：
//   '>' 就是文本流里的普通字符（每行第一个）
//   光标就是 (cy,cx) == (cursor_row,cursor_col) 的比较，显示为「反色」
//
// 逐像素流水（25MHz，无乘除），**严格 4 级、所有信号同级**：
//   级0：h_addr/v_addr -> cx/dot      （坐标）
//   级1：锁 dot1/row1/valid1/curs1/hs1/vs1/on1；daddr <= line_start[cy]+cx
//   级2：锁 dot2/row2/valid2/curs2/hs2/vs2/on2；ddata 在此级有效
//   级3：锁 dot3/row3/valid3/curs3/hs3/vs3/on3；font_rom 用 {ddata,row2} 读字模
//   级4：pix <= 光标 ? ~glyph : glyph（glyph=fdata 级3）；hsync<=hs3；vsync<=vs3
//
// 为什么要「同级」：数据、同步、消隐三者只要有任何一级之差，显示器上就是
// 1 像素/1 行的错位，而且仿真很难发现。这里全部走同一套 4 级寄存器，
// 输出时天然对齐（参考 lab07_on_board.v 的「输出级统一打拍」写法）。
//==========================================================================
module display #(
    parameter FONT_FILE = "font.hex"
) (
    input  wire         clk,
    input  wire         rst,
    // VGA 时序
    input  wire [9:0]   h_addr,
    input  wire [9:0]   v_addr,
    input  wire         vga_valid,
    input  wire         hs_raw,
    input  wire         vs_raw,
    // 行表（打包向量）
    input  wire [1169:0] line_start_flat,  // 90 x 13
    input  wire [629:0]  line_len_flat,    // 90 x 7
    // 光标
    input  wire [6:0]   view_offset, // 视口起点行
    input  wire         rb_busy,     // rebuild 进行中：行表正在被改，冻结显示
    input  wire [6:0]   cursor_row,
    input  wire [6:0]   cursor_col,
    input  wire         blink,
    // 文本流读口
    input  wire [8:0]   ddata,   // [8]=权限位, [7:0]=字符
    input  wire [11:0]  gfx_pix, // framebuffer 输出（级 1 出）
    input  wire         gfx_en,  // 图形层使能（0 = 纯文本）
    input  wire         gfx_or,  // 1 = OR 合成（文本可见），0 = 图形覆盖文本
    input  wire [1079:0] line_color_flat, // 90 x 12 行颜色 RGB
    output reg  [12:0]  daddr,   // 13 位：6300 字符
    // 像素输出
    output wire [11:0]  pix,     // 12 位 RGB
    output wire         hsync,
    output wire         vsync
);

    //------------------------------------------------------------------
    // 级0：cx / dot 计数器
    //   屏幕 640px 宽 = 71 格（0..70），所以 cx 到 71 才归零；
    //   原来到 69 就归零，x=630..639 会落到 cx=0 把第 0 格又画一遍。
    //------------------------------------------------------------------
    reg [6:0] cx;
    reg [3:0] dot;

    always @(posedge clk) begin
        if (rst) begin
            cx  <= 7'd0;
            dot <= 4'd0;
        end else if (!vga_valid) begin
            cx  <= 7'd0;
            dot <= 4'd0;
        end else if (dot == 4'd8) begin
            dot <= 4'd0;
            cx  <= (cx == 7'd71) ? 7'd0 : (cx + 7'd1);
        end else begin
            dot <= dot + 4'd1;
        end
    end

    wire [4:0] cy  = v_addr[8:4];
    wire [3:0] row = v_addr[3:0];

    // 行表快照：rebuild 期间冻结。editor 每次编辑都全量重算行表（~6300 拍），
    // 期间 line_start/line_len 是半成品，显示侧直接查会导致屏幕抖动/串行。
    reg [1169:0] ls_snap;
    reg [629:0]  ll_snap;
    always @(posedge clk) begin
        if (rst) begin
            ls_snap <= 1170'd0;
            ll_snap <= 630'd0;
        end else if (!rb_busy) begin
            ls_snap <= line_start_flat;
            ll_snap <= line_len_flat;
        end
    end

    // 视口：屏幕 30 行显示 [view_offset, view_offset+29]
    wire [6:0]  cy_abs  = view_offset + {2'd0, cy};
    wire        cy_ok   = (cy < 5'd30) && (cy_abs < 7'd90);
    wire [12:0] ls_sel  = cy_ok ? ls_snap[cy_abs*13 +: 13] : 13'd0;
    wire [6:0]  ll_sel  = cy_ok ? ll_snap [cy_abs*7  +: 7 ] : 7'd0;
    wire [12:0] d_idx   = ls_sel + {6'd0, cx};

    wire        d_valid = vga_valid && cy_ok && (cx < ll_sel) && (cy < 5'd30);
    wire [6:0]  cur_cy = cursor_row - view_offset;   // 光标在视口内的行
    wire        is_cursor_now = (cur_cy == {2'd0, cy}) && (cx == cursor_col) && blink;
    wire        on_now = vga_valid && (h_addr < 10'd630) && (v_addr < 10'd480);

    //------------------------------------------------------------------
    // 级1
    //------------------------------------------------------------------
    reg [3:0] dot1, row1;
    reg       valid1, curs1, hs1, vs1, on1;

    always @(posedge clk) begin
        if (rst) begin
            dot1 <= 4'd0; row1 <= 4'd0;
            valid1 <= 0; curs1 <= 0; hs1 <= 1; vs1 <= 1; on1 <= 0;
            daddr  <= 13'd0;
        end else begin
            dot1   <= dot;
            row1   <= row;
            valid1 <= d_valid;
            curs1  <= is_cursor_now;
            hs1    <= hs_raw;
            vs1    <= vs_raw;
            on1    <= on_now;
            daddr  <= d_idx;
        end
    end

    //------------------------------------------------------------------
    // 级2（ddata 在此级有效）
    //------------------------------------------------------------------
    reg [3:0] dot2, row2;
    reg       valid2, curs2, hs2, vs2, on2;
    reg [11:0] col2;

    always @(posedge clk) begin
        if (rst) begin
            dot2 <= 4'd0; row2 <= 4'd0; col2 <= 12'hFFF;
            valid2 <= 0; curs2 <= 0; hs2 <= 1; vs2 <= 1; on2 <= 0;
        end else begin
            dot2   <= dot1;
            row2   <= row1;
            col2   <= line_color_flat[cy_abs*12 +: 12];
            valid2 <= valid1;
            curs2  <= curs1;
            hs2    <= hs1;
            vs2    <= vs1;
            on2    <= on1;
        end
    end

    //------------------------------------------------------------------
    // 级3（字模在此级出）
    //------------------------------------------------------------------
    wire [11:0] glyph_w;
    font_rom #(.FONT_FILE(FONT_FILE)) u_font (
        .clk  (clk),
        .faddr({ddata[7:0], row2}),  // ddata 与 row2 同拍（级2），只用字符位
        .fdata(glyph_w)
    );

    reg [3:0] dot3, row3;
    reg       valid3, curs3, hs3, vs3, on3;
    reg [11:0] col3;

    always @(posedge clk) begin
        if (rst) begin
            dot3 <= 4'd0; row3 <= 4'd0; col3 <= 12'hFFF;
            valid3 <= 0; curs3 <= 0; hs3 <= 1; vs3 <= 1; on3 <= 0;
        end else begin
            dot3   <= dot2;
            row3   <= row2;
            col3   <= col2;
            valid3 <= valid2;
            curs3  <= curs2;
            hs3    <= hs2;
            vs3    <= vs2;
            on3    <= on2;
        end
    end

    //------------------------------------------------------------------
    // 级4：输出（pix / hsync / vsync 同一级、同一 always）
    //------------------------------------------------------------------
    reg [11:0] pix_r; reg hs4, vs4;

    always @(posedge clk) begin
        if (rst) begin
            pix_r <= 12'h000; hs4 <= 1'b1; vs4 <= 1'b1;
        end else begin
            // 光标反色；行末（valid3=0）时反色空格 = 整块白
            pix_r <= (on3 & (curs3 ? ~(valid3 & glyph_w[dot3])
                                   :  (valid3 & glyph_w[dot3])))
                     ? col3 : 12'h000;
            hs4 <= hs3;
            vs4 <= vs3;
        end
    end

    //------------------------------------------------------------------
    // 图形层：framebuffer 在级 1 出数据，漂到级 4 和 pix_r 对齐
    //------------------------------------------------------------------
    reg [11:0] gfx_q2, gfx_q3, gfx_q4;
    always @(posedge clk) begin
        gfx_q2 <= gfx_pix;
        gfx_q3 <= gfx_q2;
        gfx_q4 <= gfx_q3;
    end

    // 合成：gfx_or=1 时 OR（文本可见），=0 时图形覆盖文本
    wire [11:0] pix_txt = pix_r;
    assign pix = gfx_en ? (gfx_or ? (gfx_q4 | pix_txt) : gfx_q4) : pix_txt;
    assign hsync = hs4;   // 与 pix_r 同级（都是级4）
    assign vsync = vs4;

endmodule

`default_nettype wire
