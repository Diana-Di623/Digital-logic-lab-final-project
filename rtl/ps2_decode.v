`timescale 1ns / 1ps
`default_nettype none
//==========================================================================
// ps2_decode.v —— PS/2 set 2 扫描码 -> ASCII 解码器
//
// 基于 win 端 keyboard_to_ascll.v 的组合查表思路改写：
//   * 输入改成 ps2_rx 吐出的 code/valid/is_break/is_ext，内部维护
//     F0(断码)、E0(扩展) 两个前缀状态机，以及 shift / caps 状态。
//   * 特殊键不再用 0xFF 哨兵混在 ascii 里，改由 key_valid + special 区分：
//       ascii:     0x08 BackSpace / 0x0D Enter / 0x09 Tab / 0x1B Esc
//       special:   0 普通键 / 1 左 / 2 右 / 3 上 / 4 下
//   * 方向键（E0 6B/74/72/75）走 special，ascii 给 0。
//   * 长按重复：ps2_rx 对每个合法 make code 都吐 valid，本模块逐帧解码，
//     所以键盘 typematic 自动重复会自然反映出来，不需要额外逻辑。
//
// 复位：rst 高有效。
//==========================================================================
module ps2_decode (
    input  wire       clk,
    input  wire       rst,
    input  wire [7:0] code,
    input  wire       valid,
    input  wire       is_break,
    input  wire       is_ext,
    output reg  [7:0] ascii,
    output reg        key_valid,
    output reg  [3:0] special
);

    //------------------------------------------------------------------
    // set 2 扫描码 -> 基础 ASCII（无 Shift）
    //------------------------------------------------------------------
    function [7:0] base_of;
        input [7:0] c;
        begin
            case (c)
                8'h0E: base_of = 8'h60;   // `
                8'h16: base_of = 8'h31;   // 1
                8'h1E: base_of = 8'h32;   // 2
                8'h26: base_of = 8'h33;   // 3
                8'h25: base_of = 8'h34;   // 4
                8'h2E: base_of = 8'h35;   // 5
                8'h36: base_of = 8'h36;   // 6
                8'h3D: base_of = 8'h37;   // 7
                8'h3E: base_of = 8'h38;   // 8
                8'h46: base_of = 8'h39;   // 9
                8'h45: base_of = 8'h30;   // 0
                8'h4E: base_of = 8'h2D;   // -
                8'h55: base_of = 8'h3D;   // =
                8'h5D: base_of = 8'h5C;   // backslash
                8'h54: base_of = 8'h5B;   // [
                8'h5B: base_of = 8'h5D;   // ]
                8'h4C: base_of = 8'h3B;   // ;
                8'h52: base_of = 8'h27;   // '
                8'h41: base_of = 8'h2C;   // ,
                8'h49: base_of = 8'h2E;   // .
                8'h4A: base_of = 8'h2F;   // /
                8'h15: base_of = 8'h71;   // q
                8'h1D: base_of = 8'h77;   // w
                8'h24: base_of = 8'h65;   // e
                8'h2D: base_of = 8'h72;   // r
                8'h2C: base_of = 8'h74;   // t
                8'h35: base_of = 8'h79;   // y
                8'h3C: base_of = 8'h75;   // u
                8'h43: base_of = 8'h69;   // i
                8'h44: base_of = 8'h6F;   // o
                8'h4D: base_of = 8'h70;   // p
                8'h1C: base_of = 8'h61;   // a
                8'h1B: base_of = 8'h73;   // s
                8'h23: base_of = 8'h64;   // d
                8'h2B: base_of = 8'h66;   // f
                8'h34: base_of = 8'h67;   // g
                8'h33: base_of = 8'h68;   // h
                8'h3B: base_of = 8'h6A;   // j
                8'h42: base_of = 8'h6B;   // k
                8'h4B: base_of = 8'h6C;   // l
                8'h1A: base_of = 8'h7A;   // z
                8'h22: base_of = 8'h78;   // x
                8'h21: base_of = 8'h63;   // c
                8'h2A: base_of = 8'h76;   // v
                8'h32: base_of = 8'h62;   // b
                8'h31: base_of = 8'h6E;   // n
                8'h3A: base_of = 8'h6D;   // m
                8'h29: base_of = 8'h20;   // Space
                8'h5A: base_of = 8'h0D;   // Enter
                8'h66: base_of = 8'h08;   // BackSpace
                8'h0D: base_of = 8'h09;   // Tab
                8'h76: base_of = 8'h1B;   // Esc
                default: base_of = 8'hFF; // 修饰键/未定义
            endcase
        end
    endfunction

    //------------------------------------------------------------------
    // set 2 扫描码 -> Shift 版本（字母大写 / 数字符号上层）
    //------------------------------------------------------------------
    function [7:0] shift_of;
        input [7:0] c;
        begin
            case (c)
                8'h0E: shift_of = 8'h7E;  // ~
                8'h16: shift_of = 8'h21;  // !
                8'h1E: shift_of = 8'h40;  // @
                8'h26: shift_of = 8'h23;  // #
                8'h25: shift_of = 8'h24;  // $
                8'h2E: shift_of = 8'h25;  // %
                8'h36: shift_of = 8'h5E;  // ^
                8'h3D: shift_of = 8'h26;  // &
                8'h3E: shift_of = 8'h2A;  // *
                8'h46: shift_of = 8'h28;  // (
                8'h45: shift_of = 8'h29;  // )
                8'h4E: shift_of = 8'h5F;  // _
                8'h55: shift_of = 8'h2B;  // +
                8'h5D: shift_of = 8'h7C;  // |
                8'h54: shift_of = 8'h7B;  // {
                8'h5B: shift_of = 8'h7D;  // }
                8'h4C: shift_of = 8'h3A;  // :
                8'h52: shift_of = 8'h22;  // "
                8'h41: shift_of = 8'h3C;  // <
                8'h49: shift_of = 8'h3E;  // >
                8'h4A: shift_of = 8'h3F;  // ?
                8'h15: shift_of = 8'h51;  // Q
                8'h1D: shift_of = 8'h57;  // W
                8'h24: shift_of = 8'h45;  // E
                8'h2D: shift_of = 8'h52;  // R
                8'h2C: shift_of = 8'h54;  // T
                8'h35: shift_of = 8'h59;  // Y
                8'h3C: shift_of = 8'h55;  // U
                8'h43: shift_of = 8'h49;  // I
                8'h44: shift_of = 8'h4F;  // O
                8'h4D: shift_of = 8'h50;  // P
                8'h1C: shift_of = 8'h41;  // A
                8'h1B: shift_of = 8'h53;  // S
                8'h23: shift_of = 8'h44;  // D
                8'h2B: shift_of = 8'h46;  // F
                8'h34: shift_of = 8'h47;  // G
                8'h33: shift_of = 8'h48;  // H
                8'h3B: shift_of = 8'h4A;  // J
                8'h42: shift_of = 8'h4B;  // K
                8'h4B: shift_of = 8'h4C;  // L
                8'h1A: shift_of = 8'h5A;  // Z
                8'h22: shift_of = 8'h58;  // X
                8'h21: shift_of = 8'h43;  // C
                8'h2A: shift_of = 8'h56;  // V
                8'h32: shift_of = 8'h42;  // B
                8'h31: shift_of = 8'h4E;  // N
                8'h3A: shift_of = 8'h4D;  // M
                default: shift_of = 8'hFF;
            endcase
        end
    endfunction

    wire [7:0] base  = base_of(code);
    wire [7:0] sh    = shift_of(code);
    wire       alpha = (base >= 8'h61) && (base <= 8'h7A);

    //------------------------------------------------------------------
    // 前缀状态机 + 修饰键状态
    //------------------------------------------------------------------
    reg [7:0] last_make;   // 上次 make 码（去 typematic 重复）
    reg       key_down;    // 该键是否仍按下
    reg break_next;      // 下一帧是断码
    reg ext_next;        // 下一帧是扩展键
    reg shift_state;
    reg ctrl_state;
    reg caps_state;

    always @(posedge clk) begin
        if (rst) begin
            last_make  <= 8'd0;
            key_down   <= 1'b0;
            break_next <= 1'b0;
            ext_next   <= 1'b0;
            shift_state<= 1'b0;
            ctrl_state <= 1'b0;
            caps_state <= 1'b0;
            ascii      <= 8'd0;
            key_valid  <= 1'b0;
            special    <= 4'd0;
        end else begin
            key_valid <= 1'b0;

            if (valid) begin
                if (is_break) begin
                    // F0：下一帧是断码
                    break_next <= 1'b1;
                end else if (is_ext) begin
                    // E0：下一帧是扩展键
                    ext_next <= 1'b1;
                end else if (break_next) begin
                    // 断码：只关心 Shift 松开，其余忽略
                    if ((code == 8'h12) || (code == 8'h59))
                        shift_state <= 1'b0;
                    if (code == 8'h14)
                        ctrl_state <= 1'b0;     // 只在 Ctrl 断码时清
                    if (code == last_make)
                        key_down <= 1'b0;       // 该键释放
                    break_next <= 1'b0;
                    ext_next   <= 1'b0;
                end else if (ext_next) begin
                    // 扩展键：方向键
                    ext_next <= 1'b0;
                    case (code)
                        8'h6B: begin special <= ctrl_state ? 4'd8 : 4'd1;
                                     ascii <= 8'd0; key_valid <= 1'b1; end   // 左（Ctrl+左=8）
                        8'h74: begin special <= ctrl_state ? 4'd9 : 4'd2;
                                     ascii <= 8'd0; key_valid <= 1'b1; end   // 右（Ctrl+右=9）
                        8'h75: begin special <= ctrl_state ? 4'd5 : 4'd3;
                                     ascii <= 8'd0; key_valid <= 1'b1; end
                        8'h72: begin special <= ctrl_state ? 4'd6 : 4'd4;
                                     ascii <= 8'd0; key_valid <= 1'b1; end
                        8'h14: ctrl_state <= 1'b1;   // 右 Ctrl（E0 14）
                        default: ;
                    endcase
                end else begin
                    // 普通 make code
                    case (code)
                        8'h12, 8'h59: shift_state <= 1'b1;   // LShift / RShift
                        8'h58:        caps_state  <= ~caps_state; // CapsLock
                        8'h14:        ctrl_state  <= 1'b1;       // 左 Ctrl
                        8'h5A: begin                               // Enter
                            if (ctrl_state) begin
                                special   <= 4'd7;             // Ctrl+Enter：回底部
                                ascii     <= 8'd0;
                            end else begin
                                ascii     <= 8'h0D;
                                special   <= 4'd0;
                            end
                            key_valid <= 1'b1;
                        end
                        default: begin
                            // Ctrl 按下时：忽略普通字符
                            // 注意：不再做 typematic 去重 —— 长按要能产生重复字符。
                            // break 码由上面的 break_next 分支处理，不会造成双份。
                            if ((base != 8'hFF) && !ctrl_state) begin
                                ascii <= alpha
                                       ? ((shift_state ^ caps_state) ? (base - 8'h20) : base)
                                       : (shift_state ? sh : base);
                                key_valid <= 1'b1;
                                special   <= 4'd0;
                                last_make <= code;
                                key_down  <= 1'b1;
                            end
                        end
                    endcase
                end
            end
        end
    end

endmodule

`default_nettype wire
