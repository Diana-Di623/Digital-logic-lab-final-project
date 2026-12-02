`timescale 1ns / 1ps
//==========================================================================
// lab12_top_v4.v —— v4（CPU + 终端 + 串口预留）的板级顶层
//
// 核的实际端口（v4_mmio_v8 的 lab11_core_v4）：
//   clk25, rst, ps2_clk, ps2_data, uart_txd_in, uart_rxd_out,
//   vga_hs, vga_vs, vga_r[3:0], vga_g[3:0], vga_b[3:0]
//   参数 INIT_FILE（统一 RAM 的初值，$readmemh 用）→ 这里用**绝对路径**覆盖，
//   避免 Vivado 以项目目录为基准找不到 shell.hex。
//
// 引脚（Nexys A7-100T）：
//   CLK100MHZ=E3   BTNC=N17(高有效)   PS2_CLK=F4   PS2_DATA=B2
//   UART_TXD_IN=C4   UART_RXD_OUT=D4
//   VGA: R=A3/B4/C5/A4  G=C6/A5/B6/A6  B=B7/C7/D7/D8  HS=B11  VS=B12
//==========================================================================
module lab12_top (
    input  wire        CLK100MHZ,
    input  wire        rst,           // BTNC，高有效
    input  wire        ps2_clk,
    input  wire        ps2_data,
    input  wire        uart_txd_in,   // PC -> FPGA
    output wire        uart_rxd_out,  // FPGA -> PC
    output wire [3:0]  vga_r,
    output wire [3:0]  vga_g,
    output wire [3:0]  vga_b,
    output wire        vga_hs,
    output wire        vga_vs,
    output wire        aud_pwm,      // 音频 PWM（A11）
    output wire        aud_sd        // 音频 shutdown（D12）
);

    localparam INIT_FILE =
        "../sw/v4_image.hex";

    //----------------------------------------------------------------------
    // 板级 100 MHz 时钟输入：只能经过一个 IBUF，
    // 顶层逻辑（消抖）、Clock Wizard 和音频 PWM 共用这一路，避免重复驱动。
    //----------------------------------------------------------------------
    wire clk100;
    IBUF u_clk100_ibuf (
        .I (CLK100MHZ),
        .O (clk100)
    );

    //----------------------------------------------------------------------
    // BTNC 消抖：2 拍同步 + 稳定 2^20 拍（≈10.5 ms @100MHz）
    //----------------------------------------------------------------------
    reg [1:0]  btn_sync = 2'b00;
    reg        btn_db   = 1'b0;
    reg [19:0] btn_cnt  = 20'd0;

    always @(posedge clk100) begin
        btn_sync <= {btn_sync[0], rst};
        if (btn_sync[1] == btn_db) begin
            btn_cnt <= 20'd0;
        end else if (btn_cnt == 20'hF_FFFF) begin
            btn_db  <= btn_sync[1];
            btn_cnt <= 20'd0;
        end else begin
            btn_cnt <= btn_cnt + 1'b1;
        end
    end

    //----------------------------------------------------------------------
    // 25 MHz（复用 lab11 的 clk_wiz IP）
    //----------------------------------------------------------------------
    wire clk25;
    wire mmcm_locked;

    clk_wiz_25MHZ u_clk_wiz (
        .clk_in1 (clk100),
        .reset   (1'b0),
        .clk_out1(clk25),
        .locked  (mmcm_locked)
    );

    //----------------------------------------------------------------------
    // 复位：异步置位 / 同步释放（消费者全在 clk25 域）
    //----------------------------------------------------------------------
    wire arst_n = ~btn_db & mmcm_locked;

    reg [2:0] rst_sync = 3'b000;
    always @(posedge clk25 or negedge arst_n) begin
        if (!arst_n) rst_sync <= 3'b000;
        else         rst_sync <= {rst_sync[1:0], 1'b1};
    end

    wire core_rst = ~rst_sync[2];      // 核内用高有效 rst

    //----------------------------------------------------------------------
    // v4 核心
    //----------------------------------------------------------------------
    wire [7:0] ps2_scan;
    wire       ps2_scan_valid;

    lab11_core_v4 #(.INIT_FILE(INIT_FILE)) u_core (
        .clk25        (clk25),
        .rst          (core_rst),
        .ps2_clk      (ps2_clk),
        .ps2_data     (ps2_data),
        .uart_txd_in  (uart_txd_in),
        .uart_rxd_out (uart_rxd_out),
        .vga_hs       (vga_hs),
        .vga_vs       (vga_vs),
        .vga_r        (vga_r),
        .vga_g        (vga_g),
        .vga_b        (vga_b),
        .ps2_scan       (ps2_scan),
        .ps2_scan_valid (ps2_scan_valid)
    );

    //----------------------------------------------------------------------
    // 音频电子琴（PS/2 单音 + 8 位 PWM）
    //   - key_clk  = 25 MHz（复用核里的 PS/2 接收结果，不重复采样总线）
    //   - audio_clk= 100 MHz（48 kHz 正弦采样，390.625 kHz PWM）
    //----------------------------------------------------------------------
    audio_piano u_audio (
        .key_clk     (clk25),
        .key_rst     (core_rst),
        .scan_code   (ps2_scan),
        .scan_valid  (ps2_scan_valid),
        .audio_clk   (clk100),
        .audio_rst   (btn_db | ~mmcm_locked),
        .aud_pwm     (aud_pwm),
        .aud_sd      (aud_sd)
    );

endmodule
