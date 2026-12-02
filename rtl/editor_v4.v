`timescale 1ns / 1ps
`default_nettype none
//==========================================================================
// editor.v —— 文本流编辑器（v3 架构核心，重写版）
//
// 唯一真相：6300 字节文本流（90 行 × 70 列） text_stream（含 0x0D 回车符）+ cursor_idx。
// 「行」不是存储结构，而是编辑后由 REBUILD 扫描派生：
//   line_start_r[0..29]  每显示行的起始索引
//   line_len_r[0..29]    每显示行的可见字符数
//   cursor_row/col     光标的显示位置（cursor_idx 查表）
//
// 编辑操作全部退化成字符流操作：
//   打字/回车 -> 在 cursor 处插入一个字符（回车就是 0x0D）
//   退格      -> 删除 cursor 前一个字符
//   方向键    -> 只改 cursor，再重新派生显示位置
//
// 搬移/扫描都按「读一拍 + 处理一拍」两拍节拍写，text_stream 是同步读。
//==========================================================================
module editor_v4 (
    input  wire        clk,
    input  wire        rst,
    input  wire [7:0]  ascii,
    input  wire        key_valid,
    input  wire [3:0]  special,
    input  wire        color_valid,     // ANSI 颜色（保留端口，未用）
    input  wire [11:0] color_val,
    // ---- CPU MMIO 写口（v4）----
    input  wire        app_valid,  // 字符 FIFO 非空
    input  wire [19:0] app_char,   // FIFO 队首字符
    output reg         app_pop,    // 已取走一个（单拍）
    input  wire        clear_req,  // CPU 清屏
    // 文本流接口
    output reg         ts_we,
    output reg  [12:0] ts_waddr,
    output reg  [8:0]  ts_wdata,
    output reg  [12:0] ts_raddr,
    input  wire [8:0]  ts_rdata,
    // 行表（打包成向量给显示模块，Verilog-2001 不允许非打包数组做端口）
    output reg  [6:0]  view_offset,        // 视口起点行（显示窗口 30 行）
    output wire [1169:0] line_start_flat,  // 90 x 13
    output wire [629:0]  line_len_flat,    // 90 x 7
    output wire [1079:0] line_color_flat, // 90 x 12（行颜色 RGB）
    // 光标显示位置
    output wire        rb_busy,   // rebuild 进行中（显示侧据此冻结行表）
    output reg         cursor_touch,      // 光标被操作（1 拍，给显示强制亮）
    output reg  [6:0]  cursor_row,
    output reg  [6:0]  cursor_col
);

    reg [12:0] cursor;        // 光标索引 0..6299
    reg [12:0] end_idx;       // 文本流末尾（第一个未用位置）

    localparam ST_IDLE      = 5'd0,
               ST_INS_RD    = 5'd1,   // 插入搬移：读 i-1
               ST_INS_WR    = 5'd2,   // 插入搬移：写 i
               ST_INS_DONE  = 5'd3,   // 写新字符
               ST_DEL_RD    = 5'd4,   // 删除搬移：读 i+1
               ST_DEL_WR    = 5'd5,   // 删除搬移：写 i
               ST_RB_RD     = 5'd6,   // 重算：读 mem[i]
               ST_RB_JUDGE  = 5'd7,   // 重算：判断换行
               ST_INS_WAIT  = 5'd8,   // 等 text_stream 同步读
               ST_DEL_WAIT  = 5'd9,
               ST_RB_WAIT   = 5'd10,
               ST_SC_MOVE   = 5'd13,  // 滚屏：整体前移（起点直接取 line_start_r[1]）
               ST_SC_MOVE_W = 5'd14,  // 等同步读
               ST_SC_MOVE_WR= 5'd15,  // 写回
               ST_CLEAR     = 5'd16,  // 清屏：逐字节写空格
               ST_CLEAR_DONE= 5'd17,  // 清屏收尾：恢复 '>' + 行表
    ST_CLEAR_COL = 5'd18,  // 清屏后清行颜色表（i=0..89）
               ST_CLR_PERM  = 5'd18,  // 提交：清 perm（读）
               ST_CLR_WAIT  = 5'd19,  // 等同步读
               ST_CLR_WR    = 5'd20;  // 写回（rdata 有效）

    reg [4:0]  state;
    reg [12:0] i;             // 搬移/扫描索引
    reg [7:0]  ch;            // 待插入字符
    reg [6:0]  rb_row;        // 重算：当前显示行
    reg [6:0]  rb_col;        // 重算：当前列
    reg        rb_init;       // 重算：是否已初始化
    reg        after_cr;      // 刚插完 0x0D，还要补一个 '>'
    reg        cur_locked;    // 重算时是否已锁到光标位置
    reg        need_scroll;   // 自然行数 > 30，需要滚屏
    // 权限位存在 text_stream 的 bit8；这里缓存光标处和光标前一字符的权限
    // （rebuild 扫描时顺便记录，避免大位宽动态索引）
    reg          cur_perm;      // 光标位置字符的权限
    reg          prev_perm;     // 光标前一字符的权限
    reg          ins_is_user;   // 本次插入来源：1=用户按键，0=CPU 写
    reg        pend_valid;    // 键盘单脉冲锁存：忙碌/滚屏期间来的键，先存着别丢
    reg [7:0]  pend_ascii;
    reg [3:0]  pend_special;
    wire [6:0]  row_now = cur_locked ? cursor_row : rb_row;
    reg        app_pop_r;      // 上一拍 app_pop（挡 FIFO 弹出滞后一拍）
    reg [11:0] cur_color;         // 当前行颜色（RGB444）
    reg [11:0] line_color_r [0:89];   // 行颜色表（RGB444）
    reg [89:0] line_defined;          // 行颜色是否已定（首字符定色）
    reg [1:0]  esc_state;          // ANSI 转义解析状态
    reg [3:0]  esc_val;            // 转义色号
    reg [12:0] line_start_r [0:89];
    reg [6:0]  line_len_r   [0:89];

    genvar gi;
    generate
        for (gi = 0; gi < 90; gi = gi + 1) begin : pack_tbl
            assign line_start_flat[gi*13 +: 13] = line_start_r[gi];
            assign line_len_flat  [gi*7  +: 7 ] = line_len_r[gi];
            assign line_color_flat[gi*12 +: 12] = line_color_r[gi];
        end
    endgenerate
    reg [12:0] sc_start;      // 滚屏：新起点
    reg [12:0] clr_i;         // 清 perm：当前索引
    reg [12:0] clr_end;       // 清 perm：结束索引

    integer k;

    always @(posedge clk) begin
        ts_we <= 1'b0;
        app_pop <= 1'b0;
        app_pop_r <= app_pop;
        if (color_valid) cur_color <= color_val;
        cursor_touch <= 1'b0;   // 单拍脉冲：每拍默认清零

        if (rst) begin
            // 文本流初始已有 mem[0]='>'（text_stream 的 initial），
            // 所以 cursor/end_idx 要从 1 开始，否则第一个字符会覆盖提示符
            cursor    <= 13'd1;
            end_idx   <= 13'd1;
            state     <= ST_IDLE;
            i         <= 13'd0;
            ch        <= 8'h20;
            rb_row    <= 7'd0;
            rb_col    <= 7'd0;
            rb_init   <= 1'b0;
            after_cr  <= 1'b0;
            cur_perm    <= 1'b0;
            prev_perm   <= 1'b0;
            ins_is_user <= 1'b0;
            sc_start  <= 13'd0;
            cur_color <= 12'hFFF;
            line_defined <= 90'd0;
            esc_state <= 2'd0;
            esc_val   <= 4'd0;
            clr_i     <= 13'd0;
            clr_end   <= 13'd0;
            cur_locked<= 1'b0;
            need_scroll <= 1'b0;
            pend_valid <= 1'b0;
            cursor_touch <= 1'b0;
            pend_ascii <= 8'h20;
            pend_special <= 3'd0;
            cursor_row<= 7'd0;
            view_offset <= 7'd0;
            cursor_touch <= 1'b0;
            cursor_col<= 7'd0;
            for (k = 0; k < 90; k = k + 1) begin
                line_start_r[k] <= 13'd0;
                line_len_r[k]   <= 7'd0;
                line_color_r[k] <= 12'hFFF;
            end
            line_len_r[0] <= 7'd1;   // 初始就显示第一行的 '>'
        end else begin
            // 键盘 key_valid 是单脉冲：不管当前处于什么状态，先锁存下来，
            // 由 ST_IDLE 统一消费。否则滚屏/搬移期间来的键会直接消失。
            if (key_valid && !pend_valid) begin
                pend_valid   <= 1'b1;
                pend_ascii   <= ascii;
                pend_special <= special;
            end

            case (state)
            //==========================================================
            ST_IDLE: begin
                // 滚屏优先：任何"需要滚屏"的情况都先滚（含 CPU 写满）
                if (need_scroll) begin
                    need_scroll <= 1'b0;
                    sc_start    <= (line_start_r[1] > 13'd0) ? line_start_r[1] : 13'd70;
                    i           <= 13'd0;
                    state       <= ST_SC_MOVE;
                // v4：CPU 写字符 —— 光标先跳到末尾，再走普通插入路径
                // 文本流满：置 need_scroll，字符留在 FIFO 里等滚完（Q3）
                end else if (app_valid && (end_idx >= 13'd6300)) begin
                    need_scroll <= 1'b1;
                end else if (app_valid && !app_pop_r) begin
                    app_pop <= 1'b1;
                    if (app_char[7:0] == 8'h0D) begin
                        // CR：下一行颜色 = cur_color
                        ch <= 8'h0D; after_cr <= 1'b0; ins_is_user <= 1'b0;
                        i <= end_idx; cursor <= end_idx; state <= ST_INS_RD;
                        if (rb_row + 7'd1 < 7'd90) begin
                            line_color_r[rb_row + 7'd1] <= cur_color;
                            line_defined[rb_row + 7'd1] <= 1'b1;   // CR 已定色（cur_color）
                        end
                    end else begin
                        ch <= app_char[7:0]; after_cr <= 1'b0; ins_is_user <= 1'b0;
                        i <= end_idx; cursor <= end_idx; state <= ST_INS_RD;
                        // 首字符定色：该行第一个字符决定整行颜色
                        if (!line_defined[rb_row]) begin
                            line_color_r[rb_row] <= app_char[19:8];
                            line_defined[rb_row] <= 1'b1;
                        end
                    end
                end else if (clear_req) begin
                    i     <= 13'd0;
                    state <= ST_CLEAR;
                // 键盘字符写满同样的顺序：先置 need_scroll，字符留在 pend 里
                end else if (pend_valid && (pend_special == 4'd0) &&
                             (end_idx >= 13'd6300)) begin
                    need_scroll <= 1'b1;
                end else if (pend_valid && (pend_special == 4'd0)) begin
                    pend_valid <= 1'b0;                  // 消费掉这个键
                    cursor_touch <= 1'b1;                // 操作了光标：显示立即亮
                    if ((pend_ascii == 8'h0D) ||
                        ((pend_ascii >= 8'h20) && (pend_ascii <= 8'h7E))) begin
                        // 打字时若光标在只读区：先跳到底部（可编辑末尾）再插入，
                        // 保证「屏幕显示」与「shell 收到的命令」一致
                        if (((cursor != end_idx) && (cursor > 13'd0) && !prev_perm) &&
                            ((pend_ascii >= 8'h20) || (pend_ascii == 8'h0D))) begin
                            cursor <= end_idx;              // 跳到底部
                            ch          <= pend_ascii;
                            after_cr    <= 1'b0;
                            ins_is_user <= 1'b1;
                            i           <= end_idx;
                            state       <= ST_INS_RD;
                        end else if ((cursor == end_idx) ||
                            ((cursor > 13'd0) && prev_perm)) begin
                            ch          <= pend_ascii;
                            after_cr    <= 1'b0;
                            ins_is_user <= 1'b1;
                            i           <= end_idx;
                            // 回车 = 提交整行：光标先跳到行尾
                            if (pend_ascii == 8'h0D)
                                cursor <= line_start_r[cursor_row]
                                        + {6'd0, line_len_r[cursor_row]};
                            state       <= ST_INS_RD;
                        end
                    end else if (pend_ascii == 8'h08) begin
                        if ((cursor > 13'd0) && prev_perm) begin  // 目标可编辑才删
                            i     <= cursor - 13'd1;
                            state <= ST_DEL_RD;
                        end
                    end
                end else if (pend_valid) begin
                    cursor_touch <= 1'b1;                // 方向键（无论是否有效）都让光标亮
                    // 方向键只改 cursor，然后统一走 REBUILD 派生显示位置
                    // （避免「方向键自己维护 cursor_row/col」和 rebuild 两套逻辑打架）
                    pend_valid <= 1'b0;
                    case (pend_special)
                        4'd1: if ((cursor > line_start_r[cursor_row]) && prev_perm) begin   // 普通左：本行内且目标可编辑
                            cursor  <= cursor - 13'd1;
                            rb_init <= 1'b0;
                            state   <= ST_RB_RD;
                        end
                        4'd2: if ((cursor < (line_start_r[cursor_row] + {6'd0, line_len_r[cursor_row]})) && cur_perm) begin  // 普通右
                            cursor  <= cursor + 13'd1;
                            rb_init <= 1'b0;
                            state   <= ST_RB_RD;
                        end
                        4'd3: begin  // 普通上：钳制在本行（跨行请用 Option+上）
                            rb_init <= 1'b0;
                            state   <= ST_RB_RD;
                        end
                        4'd5: if (cursor_row > 7'd0) begin
                            // Ctrl+上：跨行（上一行）
                            if (cursor_col > line_len_r[cursor_row - 7'd1])
                                cursor <= line_start_r[cursor_row - 7'd1]
                                          + {7'd0, line_len_r[cursor_row - 7'd1]};
                            else
                                cursor <= line_start_r[cursor_row - 7'd1]
                                          + {7'd0, cursor_col};
                            rb_init <= 1'b0;
                            state   <= ST_RB_RD;
                        end else begin
                            rb_init <= 1'b0;
                            state   <= ST_RB_RD;
                        end
                        4'd4: begin  // 普通下：钳制在本行（跨行请用 Option+下）
                            rb_init <= 1'b0;
                            state   <= ST_RB_RD;
                        end
                        4'd8: if (cursor > 13'd0) begin   // Ctrl+左：自由左移（不看 perm）
                            cursor  <= cursor - 13'd1;
                            rb_init <= 1'b0;
                            state   <= ST_RB_RD;
                        end
                        4'd9: if (cursor < end_idx) begin  // Ctrl+右：自由右移（不看 perm）
                            cursor  <= cursor + 13'd1;
                            rb_init <= 1'b0;
                            state   <= ST_RB_RD;
                        end
                        4'd7: begin  // Ctrl+Enter：回到最后一行末尾
                            cursor  <= end_idx;
                            rb_init <= 1'b0;
                            state   <= ST_RB_RD;
                        end
                        4'd6: if (cursor_row < rb_row) begin
                            // Ctrl+下：跨行（下一行）
                            if (cursor_col > line_len_r[cursor_row + 7'd1])
                                cursor <= line_start_r[cursor_row + 7'd1]
                                        + {7'd0, line_len_r[cursor_row + 7'd1]};
                            else
                                cursor <= line_start_r[cursor_row + 7'd1]
                                        + {7'd0, cursor_col};
                            rb_init <= 1'b0;
                            state   <= ST_RB_RD;
                        end else begin
                            rb_init <= 1'b0;
                            state   <= ST_RB_RD;
                        end
                        default: ;
                    endcase
                end
            end

            //==========================================================
            // 插入搬移：[cursor, end) 右移一格，从 end 往 cursor+1 做
            //==========================================================
            ST_INS_RD: begin
                if (i <= cursor) begin
                    state <= ST_INS_DONE;
                end else begin
                    ts_raddr <= i - 13'd1;      // 读 i-1
                    state    <= ST_INS_WAIT;
                end
            end
            ST_INS_WAIT: begin
                state <= ST_INS_WR;             // 等同步读数据有效
            end
            ST_INS_WR: begin
                ts_we    <= 1'b1;
                ts_waddr <= i;
                ts_wdata <= ts_rdata;           // 上一拍读出的 mem[i-1]
                i        <= i - 13'd1;
                state    <= ST_INS_RD;
            end
            ST_INS_DONE: begin
                ts_we    <= 1'b1;
                ts_waddr <= cursor;
                ts_wdata <= {ins_is_user, ch};
                if (end_idx < 13'd6300) begin
                    end_idx <= end_idx + 13'd1;
                    cursor  <= cursor + 13'd1;
                end
                if (ins_is_user && (ch == 8'h0D)) begin
                    // 用户提交：把整个文本流的 perm 清 0（之后新输入 perm=1）
                    clr_i    <= 13'd0;
                    clr_end  <= end_idx;
                    state    <= ST_CLR_PERM;
                end else begin
                    rb_init  <= 1'b0;
                    state    <= ST_RB_RD;
                end
            end

            //==========================================================
            // 删除搬移：(cursor, end) 左移一格，从 cursor 往 end-1 做
            //==========================================================
            ST_DEL_RD: begin
                if (i >= end_idx) begin
                    ts_we    <= 1'b1;
                    ts_waddr <= end_idx;        // 清掉末尾多余格
                    ts_wdata <= 9'h020;
                    if (end_idx > 13'd0) end_idx <= end_idx - 13'd1;
                    if (cursor  > 13'd0) cursor  <= cursor - 13'd1;
                    rb_init  <= 1'b0;
                    state    <= ST_RB_RD;
                end else begin
                    ts_raddr <= i + 13'd1;      // 读 i+1
                    state    <= ST_DEL_WAIT;
                end
            end
            ST_DEL_WAIT: begin
                state <= ST_DEL_WR;
            end
            ST_DEL_WR: begin
                ts_we    <= 1'b1;
                ts_waddr <= i;
                ts_wdata <= ts_rdata;
                i        <= i + 13'd1;
                state    <= ST_DEL_RD;
            end

            ST_CLR_PERM: begin
                if (clr_i < clr_end) begin
                    ts_raddr <= clr_i;
                    state    <= ST_CLR_WAIT;
                end else begin
                    rb_init  <= 1'b0;
                    state    <= ST_RB_RD;
                end
            end
            ST_CLR_WAIT: begin
                state <= ST_CLR_WR;      // 再等一拍，rdata 才有效
            end
            ST_CLR_WR: begin
                ts_we    <= 1'b1;
                ts_waddr <= clr_i;
                ts_wdata <= {1'b0, ts_rdata[7:0]};   // 字符不变，perm 清 0
                clr_i    <= clr_i + 13'd1;
                state    <= ST_CLR_PERM;
            end

            //==========================================================
            // 重算行表 + 光标显示位置
            //==========================================================
            ST_RB_RD: begin
                if (!rb_init) begin
                    // 初始化：先清空所有行（避免删行后旧行残留在屏幕上）
                    rb_init  <= 1'b1;
                    cur_locked <= 1'b0;
                    rb_row   <= 7'd0;
                    rb_col   <= 7'd0;
                    i        <= 13'd0;
                    line_start_r[0] <= 13'd0;
                    for (k = 0; k < 90; k = k + 1) begin
                        line_start_r[k] <= 13'd0;
                        line_len_r[k]   <= 7'd0;
                    end
                end else if (i < end_idx) begin
                    ts_raddr <= i;
                    state    <= ST_RB_WAIT;
                end else begin
                    // 收尾：最后一行长度 + 光标位置（只有在扫描中没锁到时才用末尾）
                    line_len_r[rb_row] <= rb_col;
                    if (!cur_locked) begin
                        cursor_row <= rb_row;
                        cursor_col <= rb_col;
                    end
                    // 视口跟随光标：光标在窗口外时滚动窗口
                    // row_now = 本次 rebuild 后的光标行
                    if (row_now >= view_offset + 7'd30)
                        view_offset <= row_now - 7'd29;   // 往下滚
                    else if (row_now < view_offset)
                        view_offset <= row_now;           // 往上滚
                    else
                        view_offset <= view_offset;       // 窗口不动
                    state <= ST_IDLE;
                end
            end
            ST_RB_WAIT: begin
                state <= ST_RB_JUDGE;
            end

            //==========================================================
            // 滚屏：文本流满时，找到第一行结束（0x0D 或第 70 个字符），
            // 把后面的整体前移，丢掉开头这一行。
            //==========================================================
            ST_SC_MOVE: begin
                if ((sc_start + i) < end_idx) begin
                    ts_raddr <= sc_start + i;
                    state    <= ST_SC_MOVE_W;
                end else begin
                    // 搬完：更新 end_idx / cursor，然后重新 rebuild
                    end_idx <= end_idx - sc_start;
                    if (cursor >= sc_start) cursor <= cursor - sc_start;
                    else cursor <= 13'd0;
                    // 滚屏：行颜色表随行前移（方案 A：搬表）
                    for (k = 0; k < 89; k = k + 1) begin
                        line_color_r[k] <= line_color_r[k + 1];
                        line_defined[k] <= line_defined[k + 1];
                    end
                    line_color_r[89] <= 12'hFFF;
                    line_defined[89] <= 1'b0;
                    rb_init  <= 1'b0;
                    state    <= ST_RB_RD;
                end
            end
            ST_SC_MOVE_W: begin
                state <= ST_SC_MOVE_WR;        // 等 text_stream 同步读数据
            end
            ST_SC_MOVE_WR: begin
                ts_we    <= 1'b1;
                ts_waddr <= i;
                ts_wdata <= ts_rdata;
                i        <= i + 13'd1;
                state    <= ST_SC_MOVE;
            end
            //==========================================================
            // 清屏：把 6300 字节全写成空格，然后恢复 '>' + 行表
            //==========================================================
            ST_CLEAR: begin
                ts_we    <= 1'b1;
                ts_waddr <= i;
                ts_wdata <= 9'h020;
                i        <= i + 13'd1;
                if (i == 13'd6299) state <= ST_CLEAR_DONE;
            end
            ST_CLEAR_DONE: begin
                ts_we    <= 1'b1;
                ts_waddr <= 13'd0;
                ts_wdata <= 9'h03E;     // '>'（只读）
                end_idx  <= 13'd1;
                cursor   <= 13'd1;
                after_cr <= 1'b0;
                rb_init  <= 1'b0;
                i        <= 13'd0;      // 准备清颜色表
                state    <= ST_CLEAR_COL;
            end
            // 清屏后把 90 行的颜色表也复位成白色，否则旧颜色会留在
            // 空白行上，导致清屏后屏幕仍然是花的
            ST_CLEAR_COL: begin
                line_color_r[i[6:0]] <= 12'hFFF;
                line_defined[i[6:0]] <= 1'b0;
                if (i == 13'd89) begin
                    state <= ST_RB_RD;
                end else begin
                    i <= i + 13'd1;
                end
            end

            ST_RB_JUDGE: begin
                // 记下光标处 / 光标前一字符的权限（rdata 此时有效）
                if (i == cursor)         cur_perm  <= ts_rdata[8];
                if (i + 13'd1 == cursor) prev_perm <= ts_rdata[8];
                // 扫到光标所在位置时把显示位置锁下来（否则光标总跑到末尾）
                if (i == cursor) begin
                    cursor_row <= rb_row;
                    cursor_col <= rb_col;
                    cur_locked <= 1'b1;
                end
                // ts_rdata 是 mem[i]（上一拍设的地址）
                if (ts_rdata[7:0] == 8'h0D) begin
                    line_len_r[rb_row] <= rb_col;
                    rb_col <= 7'd0;
                    if (rb_row < 7'd89) begin
                        line_start_r[rb_row + 7'd1] <= i + 13'd1;
                        rb_row <= rb_row + 7'd1;
                    end else begin
                        // 已经到第 90 个自然行，后面还有 CR -> 需要滚屏
                        need_scroll <= 1'b1;
                    end
                end else if (rb_col == 7'd69) begin
                    line_len_r[rb_row] <= 7'd70;
                    rb_col <= 7'd0;
                    if (rb_row < 7'd89) begin
                        line_start_r[rb_row + 7'd1] <= i + 13'd1;
                        rb_row <= rb_row + 7'd1;
                    end else begin
                        // 已经到第 90 个自然行，后面还有字符 -> 需要滚屏
                        need_scroll <= 1'b1;
                    end
                end else begin
                    rb_col <= rb_col + 7'd1;
                end
                i     <= i + 13'd1;
                state <= ST_RB_RD;
            end

            default: state <= ST_IDLE;
            endcase
        end
    end

    // rebuild 期间行表正在被改，显示侧要冻结
    assign rb_busy = (state == ST_RB_RD) || (state == ST_RB_WAIT) ||
                     (state == ST_RB_JUDGE);

endmodule

`default_nettype wire
