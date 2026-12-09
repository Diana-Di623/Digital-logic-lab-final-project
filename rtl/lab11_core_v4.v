`timescale 1ns / 1ps
`default_nettype none
//==========================================================================
// lab11_core_v4.v —— v4 整机核（CPU + 冯诺依曼内存 + MMIO + v3 显示）
//
//   PS/2 -> ps2_decode ─┬─> editor_v4（用户打字回显，v3 行为）
//                       └─> kb_fifo（给 CPU 的键盘缓冲）
//   CPU <-> unified_ram（64KiB，指令+数据）
//   0x00200000 写 -> editor_v4 追加写（光标跳到末尾）
//   0x00200008 写 1 -> editor_v4 清屏
//   0x00300000 读 -> kb_fifo 弹键；0x00300004 读 -> 非空状态
//   editor_v4 + text_stream + display + vga_ctrl -> 屏幕（v3 原样）
//
// 地址译码一律用 daddr[31:20]（win 提醒的别名问题）。
//==========================================================================
module lab11_core_v4 #(
    parameter INIT_FILE = "../sw/shell.hex"
) (
    input  wire clk25,
    input  wire rst,
    input  wire ps2_clk,
    input  wire ps2_data,
    input  wire uart_txd_in,
    output wire uart_rxd_out,
    output wire vga_hs,
    output wire vga_vs,
    output wire [3:0] vga_r,
    output wire [3:0] vga_g,
    output wire [3:0] vga_b,
    output reg  [3:0] audio_note_data,
    output reg        audio_note_valid,
    output reg  [2:0] audio_volume,
    output reg [31:0] audio_hold_cycles,
    input wire sd_cd,
    input wire sd_dat0,
    output wire sd_sck,
    output wire sd_cmd,
    output wire sd_dat3
);


    //------------------------------------------------------------------
    // PS/2 键盘
    //------------------------------------------------------------------
    wire [7:0] scan;
    wire scan_valid, is_break, is_ext;
    ps2_rx u_ps2 (
        .clk(clk25), .rst(rst), .ps2_clk(ps2_clk), .ps2_data(ps2_data),
        .code(scan), .valid(scan_valid), .is_break(is_break), .is_ext(is_ext)
    );

    wire [7:0] k_ascii;
    wire       k_valid;
    wire [3:0]  k_special;
    ps2_decode u_dec (
        .clk(clk25), .rst(rst), .code(scan), .valid(scan_valid),
        .is_break(is_break), .is_ext(is_ext),
        .ascii(k_ascii), .key_valid(k_valid), .special(k_special)
    );

    //------------------------------------------------------------------
    // 编辑器（v3 + CPU 写口）
    //------------------------------------------------------------------
    wire        app_valid, app_pop, clear_req, app_full;
    wire [19:0] app_char;
    wire        ts_we;
    wire [12:0] ts_waddr, ts_raddr;
    wire [8:0]  ts_wdata, ts_rdata;
    wire        rb_busy;
    wire [1169:0] line_start_flat;
    wire [629:0]  line_len_flat;
    wire [1079:0] line_color_flat;
    wire          color_wr;
    reg  [11:0]   cur_color;   // 当前行颜色 RGB444（0x002+0x0C 写）
    wire [31:0]   din;      // MMIO 写数据（提前声明，editor 例化要用）
    wire [31:0]   dmem_dout;
    wire [11:0]   seg;      // MMIO 段
    wire [11:0]   off;      // MMIO 偏移
    wire [6:0]  cursor_row;
    wire [6:0]  view_offset;
    wire        cursor_touch;
    wire [6:0]  cursor_col;

    editor_v4 u_ed (
        .clk(clk25), .rst(rst),
        .ascii(k_ascii), .key_valid(k_valid), .special(k_special),
        .app_valid(app_valid), .app_char(app_char), .app_pop(app_pop),
        .clear_req(clear_req),
        .ts_we(ts_we), .ts_waddr(ts_waddr), .ts_wdata(ts_wdata),
        .ts_raddr(ts_raddr), .ts_rdata(ts_rdata),
        .rb_busy(rb_busy),
        .view_offset(view_offset),
        .line_start_flat(line_start_flat), .line_len_flat(line_len_flat),
        .line_color_flat(line_color_flat),
        .color_valid(color_wr), .color_val(din[11:0]),
        .cursor_touch(cursor_touch),
        .cursor_row(cursor_row), .cursor_col(cursor_col)
    );

    wire [12:0] daddr_disp;
    wire [8:0]  ddata_disp;
    text_stream #(.DEPTH(6300), .AW(13)) u_ts (
        .clk(clk25), .we(ts_we), .waddr(ts_waddr), .wdata(ts_wdata),
        .raddr(ts_raddr), .rdata(ts_rdata),
        .daddr(daddr_disp), .ddata(ddata_disp)
    );

    //------------------------------------------------------------------
    // VGA + 显示（v3 原样）
    //------------------------------------------------------------------
    wire [9:0] h_addr, v_addr;
    wire hs_raw, vs_raw, vga_valid;
    vga_ctrl u_vga (
        .pclk(clk25), .reset(rst), .vga_data(12'd0),
        .h_addr(h_addr), .v_addr(v_addr),
        .hsync(hs_raw), .vsync(vs_raw), .valid(vga_valid),
        .vga_r(), .vga_g(), .vga_b()
    );

    // 1Hz 光标闪烁（半周期 0.5s = 12.5M 拍 @25MHz）
    reg [24:0] blink_div;
    reg        blink_1hz;
    always @(posedge clk25) begin
        if (rst) begin
            blink_div <= 25'd0;
            blink_1hz <= 1'b1;
        end else if (blink_div == 25'd12_499_999) begin
            blink_div <= 25'd0;
            blink_1hz <= ~blink_1hz;
        end else begin
            blink_div <= blink_div + 25'd1;
        end
    end

    reg [24:0] blink_cnt;
    always @(posedge clk25) begin
        if (rst) blink_cnt <= 25'd0;
        else if (cursor_touch) blink_cnt <= 25'd4194304;  // 2^22：跳到「亮」相位起点
        else     blink_cnt <= blink_cnt + 25'd1;
    end

    wire [11:0] pix;
    display u_disp (
        .clk(clk25), .rst(rst),
        .h_addr(h_addr), .v_addr(v_addr), .vga_valid(vga_valid),
        .hs_raw(hs_raw), .vs_raw(vs_raw),
        .rb_busy(rb_busy),
        .view_offset(view_offset),
        .line_start_flat(line_start_flat), .line_len_flat(line_len_flat),
        .line_color_flat(line_color_flat),
        .cursor_row(cursor_row), .cursor_col(cursor_col),
        .blink(blink_1hz),
        .ddata(ddata_disp), .daddr(daddr_disp),
        .pix(pix), .hsync(vga_hs), .vsync(vga_vs)
    );

    assign vga_r = pix[11:8];
    assign vga_g = pix[7:4];
    assign vga_b = pix[3:0];

    //------------------------------------------------------------------
    // 键盘缓冲
    //------------------------------------------------------------------
    wire [7:0] kb_data;
    wire       kb_empty;
    wire       kb_full;
    wire       kb_clear;   // 清空键盘 FIFO（0x003+0x1C）
    wire       mem_valid;   // CPU 的 MEM 级有效拍
    wire       kb_rd;
    kb_fifo u_kb (
        .clk(clk25), .rst(rst),
        .key_valid(k_valid), .ascii(k_ascii), .special(k_special),
        .clear(kb_clear),
        .rd_en(kb_rd), .rd_data(kb_data), .is_empty(kb_empty), .is_full(kb_full)
    );

    //------------------------------------------------------------------
    // CPU + 统一内存
    //------------------------------------------------------------------
    wire [31:0] iaddr, idata;
    wire [31:0] daddr;
    wire [2:0]  dmemop;
    wire        dwe;
    wire        dmemre;
    wire        stall_cpu;
    wire        timer_irq;
    // MMIO 单拍触发：dwe/dmemre 取上升沿（CPU 可能给两拍）
    reg dwe_d, dmemre_d;
    always @(posedge clk25) begin
        if (rst) begin dwe_d <= 1'b0; dmemre_d <= 1'b0; end
        else begin dwe_d <= dwe; dmemre_d <= dmemre; end
    end
    // 用 ce 而非上升沿：连续两条 store 之间 dwe 不回 0，边沿会漏
    // 同一条 store 的两拍只有一拍 ce=1 ⇒ 恰好触发一次
    wire backpress;
    wire disp_store;
    wire app_wr;
    wire cpu_ce = ~backpress;
    reg  cpu_ce_d;              // 上一拍 ce（打断组合环：ce -> dwe_p -> disp_store -> backpress -> ce）
    always @(posedge clk25) cpu_ce_d <= cpu_ce;
    wire dwe_p  = dwe & cpu_ce_d & ~stall_cpu;

    // 破坏性读去重：同一条 load 在 MEM 停两拍时地址不变 ⇒ 只触发一次
    reg [31:0] last_rd_addr;
    reg        last_rd_valid;
    wire new_read = dmemre && (!last_rd_valid || (daddr != last_rd_addr));
    always @(posedge clk25) begin
        if (rst) begin
            last_rd_addr  <= 32'd0;
            last_rd_valid <= 1'b0;
        end else begin
            last_rd_addr  <= daddr;
            last_rd_valid <= dmemre;
        end
    end
    wire [31:0] ram_dout;

    //==================================================================
    // UART（MMIO 0x005）：8O1 115200，TX/RX 各 16 深 FIFO
    //==================================================================
    wire is_uart = (seg == 12'h005);
    wire is_audio = (seg == 12'h006);
    wire is_sd = (seg == 12'h007);
    wire audio_wr = is_audio && dwe_p && !stall_cpu;
    wire sd_wr = is_sd && dwe_p && !stall_cpu;
    reg sd_selected;
    reg [7:0] sd_divider;
    reg [7:0] sd_tx;
    reg sd_start;
    wire [7:0] sd_rx;
    wire sd_busy, sd_done;
    assign sd_dat3 = ~sd_selected;
    sd_spi u_sd_spi (
        .clk(clk25), .rst(rst), .start(sd_start), .tx_data(sd_tx),
        .divider(sd_divider), .miso(sd_dat0), .sck(sd_sck),
        .mosi(sd_cmd), .rx_data(sd_rx), .busy(sd_busy), .done(sd_done)
    );
    always @(posedge clk25) begin
        if (rst) begin
            sd_selected <= 1'b0;
            sd_divider <= 8'd31; // 390.625 kHz: safe initialization speed
            sd_tx <= 8'hff;
            sd_start <= 1'b0;
        end else begin
            sd_start <= 1'b0;
            if (sd_wr) begin
                case (off)
                    12'h000: sd_selected <= din[0];
                    12'h004: sd_divider <= din[7:0];
                    12'h008: if (!sd_busy && !sd_start) begin
                        sd_tx <= din[7:0];
                        sd_start <= 1'b1;
                    end
                    default: ;
                endcase
            end
        end
    end

    // ---- 串口镜像：显示写（0x002+0）同时推 UART TX ----
    reg mirror_en;
    always @(posedge clk25) begin
        if (rst) mirror_en <= 1'b1;
        else if ((daddr[31:20] == 12'h002) && dwe_p && !stall_cpu && (daddr[11:0] == 12'h010))
            mirror_en <= din[0];
    end
    wire uart_mirror = mirror_en && (daddr[31:20] == 12'h002) && dwe_p
                     && !stall_cpu && (daddr[11:0] == 12'h000);

    // ---- TX ----
    wire        uart_tx_wr  = (is_uart && dwe_p && !stall_cpu && (off == 12'h008)) || uart_mirror;
    wire        uart_tx_pop;
    wire [7:0]  uart_tx_head;
    wire        uart_tx_empty, uart_tx_full;
    wire        uart_tx_busy;
    reg         uart_tx_start;
    reg         tx_pending;

    uart_fifo u_txfifo (
        .clk(clk25), .rst(rst),
        .wr_en(uart_tx_wr), .wr_data(din[7:0]),
        .rd_en(uart_tx_pop), .rd_data(uart_tx_head),
        .is_empty(uart_tx_empty), .is_full(uart_tx_full)
    );
    uart_tx #(.CLKS_PER_BIT(217)) u_tx (
        .clk(clk25), .rst(rst), .tx_data(uart_tx_head),
        .tx_start(uart_tx_start), .tx_line(uart_rxd_out), .tx_busy(uart_tx_busy)
    );
    always @(posedge clk25) begin
        if (rst) begin
            tx_pending    <= 1'b0;
            uart_tx_start <= 1'b0;
        end else begin
            uart_tx_start <= 1'b0;
            if (tx_pending) begin
                if (!uart_tx_busy) begin
                    uart_tx_start <= 1'b1;
                    tx_pending    <= 1'b0;
                end
            end else if (!uart_tx_empty && !uart_tx_busy) begin
                tx_pending <= 1'b1;
            end
        end
    end
    assign uart_tx_pop = uart_tx_start;

    // ---- RX ----
    wire [7:0]  uart_rx_head;
    wire        uart_rx_empty, uart_rx_full;
    wire        uart_rx_rd = is_uart && dmemre && mem_valid && (off == 12'h000) && !uart_rx_empty;
    wire [7:0]  uart_rx_data;
    wire        uart_rx_valid;
    reg         uart_rx_ovf;

    uart_rx #(.CLKS_PER_BIT(217)) u_rx (
        .clk(clk25), .rst(rst), .rx_line(uart_txd_in),
        .rx_data(uart_rx_data), .rx_valid(uart_rx_valid)
    );
    uart_fifo u_rxfifo (
        .clk(clk25), .rst(rst),
        .wr_en(uart_rx_valid), .wr_data(uart_rx_data),
        .rd_en(uart_rx_rd), .rd_data(uart_rx_head),
        .is_empty(uart_rx_empty), .is_full(uart_rx_full)
    );
    always @(posedge clk25) begin
        if (rst) uart_rx_ovf <= 1'b0;
        else if (uart_rx_valid && uart_rx_full) uart_rx_ovf <= 1'b1;
        else if (uart_rx_rd)                   uart_rx_ovf <= 1'b0;
    end

    // ---- cpureset ----
    reg uart_cpureset;
    always @(posedge clk25) begin
        if (rst) uart_cpureset <= 1'b0;
        else     uart_cpureset <= is_uart && dwe_p && !stall_cpu && (off == 12'h010) && din[0];
    end
    wire cpu_rst = rst | uart_cpureset;

    //==================================================================
    // 音频 MMIO（0x006）：键位映射完全由软件决定
    //   +0x00 写：bit3=发声，bit2:0=音符编号；每次写入都产生触发脉冲
    //   +0x04 读写：音量 0..4
    //   +0x08 读写：自动持续的 25 MHz 时钟拍数，0=持续发声
    //==================================================================
    always @(posedge clk25) begin
        if (rst) begin
            audio_note_data   <= 4'd0;
            audio_note_valid  <= 1'b0;
            audio_volume      <= 3'd2;
            audio_hold_cycles <= 32'd6_250_000;
        end else if (uart_cpureset) begin
            audio_note_data   <= 4'd0;
            audio_note_valid  <= 1'b1; // CPU 软复位时立即停止当前音符
            audio_volume      <= 3'd2;
            audio_hold_cycles <= 32'd6_250_000;
        end else begin
            audio_note_valid <= 1'b0;
            if (audio_wr && (off == 12'h000)) begin
                audio_note_data  <= din[3:0];
                audio_note_valid <= 1'b1;
            end
            if (audio_wr && (off == 12'h004))
                audio_volume <= (din[2:0] > 3'd4) ? 3'd4 : din[2:0];
            if (audio_wr && (off == 12'h008))
                audio_hold_cycles <= din;
        end
    end

    rv32ip #(.IRQ_VECTOR(32'h0000_1FC0)) u_cpu (
        .clock(clk25), .reset(cpu_rst), .ce(cpu_ce), .irq(timer_irq),
        .imemaddr(iaddr), .imemdataout(idata), .imemclk(),
        .dmemaddr(daddr), .dmemdataout(dmem_dout), .dmemdatain(din),
        .dmemrdclk(), .dmemwrclk(), .dmemop(dmemop), .dmemwe(dwe),
        .dmemre(dmemre), .stall_o(stall_cpu), .mem_valid(mem_valid), .dbgdata()
    );

    wire mem_clk = ~clk25;

    // 25MHz 定时器：0x00400000 读 32 位周期计数（回绕 171 秒）
    reg [31:0] timer_cnt;
    always @(posedge clk25) begin
        if (rst) timer_cnt <= 32'd0;
        else     timer_cnt <= timer_cnt + 32'd1;
    end

    // uptime 秒（0x004+0x04）：25MHz 分频到 1 秒，136 年回绕
    reg [24:0] sec_div;
    reg [31:0] uptime_cnt;
    always @(posedge clk25) begin
        if (rst) begin
            sec_div    <= 25'd0;
            uptime_cnt <= 32'd0;
        end else if (sec_div == 25'd24_999_999) begin
            sec_div    <= 25'd0;
            uptime_cnt <= uptime_cnt + 32'd1;
        end else begin
            sec_div <= sec_div + 25'd1;
        end
    end

    assign seg = daddr[31:20];
    assign off = daddr[11:0];
    wire is_ram  = (seg == 12'h000) || (seg == 12'h001);
    wire is_disp = (seg == 12'h002);
    wire is_kb   = (seg == 12'h003);
    assign kb_clear = is_kb && dwe_p && !stall_cpu && (off == 12'h01C);   // 清空键盘 FIFO
    wire is_timer= (seg == 12'h004);

    //==================================================================
    // 简单定时中断（25 MHz 时钟域）
    //   +0x08 周期拍数（非零）
    //   +0x0C 控制：bit0=使能，bit1=周期模式
    //   +0x10 挂起：读 bit0；写 1 清除
    //==================================================================
    reg [31:0] irq_period;
    reg [31:0] irq_countdown;
    reg        irq_enable;
    reg        irq_periodic;
    reg        irq_pending;
    wire       timer_wr = is_timer && dwe_p && !stall_cpu;

    assign timer_irq = irq_pending;

    always @(posedge clk25) begin
        if (rst) begin
            irq_period    <= 32'd25_000_000;
            irq_countdown <= 32'd25_000_000;
            irq_enable    <= 1'b0;
            irq_periodic  <= 1'b0;
            irq_pending   <= 1'b0;
        end else begin
            if (timer_wr && (off == 12'h008) && (din != 32'd0)) begin
                irq_period <= din;
                if (!irq_enable)
                    irq_countdown <= din;
            end

            if (timer_wr && (off == 12'h00C)) begin
                irq_enable    <= din[0];
                irq_periodic  <= din[1];
                irq_countdown <= irq_period;
                if (!din[0])
                    irq_pending <= 1'b0;
            end else if (irq_enable) begin
                if (irq_countdown <= 32'd1) begin
                    irq_pending <= 1'b1;
                    if (irq_periodic)
                        irq_countdown <= irq_period;
                    else
                        irq_enable <= 1'b0;
                end else begin
                    irq_countdown <= irq_countdown - 32'd1;
                end
            end

            if (timer_wr && (off == 12'h010) && din[0])
                irq_pending <= 1'b0;
        end
    end
    assign color_wr = is_disp && dwe_p && (off == 12'h00C);   // 写行颜色（0..7）
    always @(posedge clk25) begin
        if (rst)            cur_color <= 12'hFFF;
        else if (color_wr)  cur_color <= din[11:0];
    end

    // MMIO 副作用只在「非 stall 拍」触发：同一指令在 MEM 停两拍时只有一拍 stall=0，
    // 背靠背指令各自都有 stall=0 拍 => 恰好区分（详见 README 不变量）
    wire [7:0] app_byte = din >> (8 * daddr[1:0]);
    assign disp_store = is_disp && dwe_p && !stall_cpu && (off == 12'h000);
    // 只按 app_fifo 回压：uart_fifo 已扩到 512（与 app_fifo 对齐），
    // 若再按 uart_tx_full 回压，ce=0 时 ce_d 仍为 1 ⇒ dwe_p 重复 ⇒ 串口出现 00
    assign backpress  = disp_store && app_full;
    assign app_wr     = disp_store && !app_full;
    assign clear_req = is_disp && dwe_p && (off == 12'h008) && din[0];

    // 键盘弹键：用 CPU 的 dmemre（真正的 load）单拍触发，不再用「地址段+非写」误判
    // 只在 stall=0 的拍 pop：同一 load 的两拍里只有一拍 stall=0，
    // 而背靠背的两条 load 各自都有 stall=0 拍 => 正好区分
    wire kb_pop = is_kb && dmemre && mem_valid && (off == 12'h000) && !kb_empty;
    assign kb_rd = kb_pop;

    // MMIO 读必须和 RAM 同深（RAM 是 ~clk 同步读 1 拍），否则 CPU 采到的
    // 是上一个周期的数据 —— 这正是 shell 读键盘读不到内容的原因。
    wire [9:0] app_free;
    // MMIO 读：组合直通（配合上面的沿去重，同一拍数据有效且只 pop 一次）
    wire [31:0] mmio_comb = is_kb ? ((off == 12'h004) ? {31'd0, !kb_empty}
                                                     : {24'd0, kb_data})
                                 : 32'd0;
    assign dmem_dout = is_kb   ? mmio_comb
                     : is_timer ? ((off == 12'h004) ? uptime_cnt :
                                   (off == 12'h008) ? irq_period :
                                   (off == 12'h00C) ? {30'd0, irq_periodic, irq_enable} :
                                   (off == 12'h010) ? {31'd0, irq_pending} : timer_cnt)
                     : is_uart ? ((off == 12'h000) ? {24'd0, uart_rx_head} :
                                  (off == 12'h004) ? {31'd0, !uart_rx_empty} :
                                  (off == 12'h00C) ? {30'd0, uart_rx_ovf, uart_tx_full} :
                                  32'd0)
                     : is_audio ? ((off == 12'h000) ? {28'd0, audio_note_data} :
                                   (off == 12'h004) ? {29'd0, audio_volume} :
                                   (off == 12'h008) ? audio_hold_cycles : 32'd0)
                     : is_sd ? ((off == 12'h000) ? {31'd0, sd_selected} :
                                (off == 12'h004) ? {24'd0, sd_divider} :
                                (off == 12'h008) ? {24'd0, sd_rx} :
                                (off == 12'h00c) ? {29'd0, sd_cd, sd_done, sd_busy} : 32'd0)
                     : (is_ram ? ram_dout : 32'd0);

    // 数据写：字节使能 + 只写 RAM 段
    wire [3:0] st_we = dwe ? ((dmemop == 3'b000) ? (4'b0001 << daddr[1:0]) :
                              (dmemop == 3'b001) ? (daddr[1] ? 4'b1100 : 4'b0011) :
                                                  4'b1111) : 4'b0000;
    wire [3:0] web = st_we & {4{is_ram}};

    unified_ram #(.INIT_FILE(INIT_FILE)) u_ram (
        .clka(mem_clk), .addra(iaddr[15:2]), .douta(idata),
        .clkb(mem_clk), .addrb(daddr[15:2]),
        .web(web), .dinb(din),
        .memop(dmemop), .byte_off(daddr[1:0]),
        .doutb(ram_dout)
    );

    // CPU 写字符 FIFO（CPU 快、editor 慢，必须缓冲）
    app_fifo u_appfifo (
        .clk(clk25), .rst(rst),
        .wr_en(app_wr), .wr_data({cur_color, din[7:0]}),
        .rd_en(app_pop), .rd_data(app_char),
        .valid(app_valid), .full(app_full), .free(app_free)
    );

endmodule

`default_nettype wire
