`timescale 1ns / 1ps
//==========================================================================
// lab12_top_v4.v —— v4（CPU + 终端 + 串口预留）的板级顶层
//
// 核的实际端口（v4_mmio_v8 的 lab11_core_v4）：
//   clk25, rst, ps2_clk, ps2_data, uart_txd_in, uart_rxd_out,
//   vga_hs, vga_vs, vga_r[3:0], vga_g[3:0], vga_b[3:0]
//   参数 INIT_FILE（统一 RAM 的初值，$readmemh 用）相对 unified_ram.v
//   所在的 rtl/ 目录解析，因此 ../sw/v4_image.hex 指向程序镜像。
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
    output wire        aud_pwm,
    output wire        aud_sd
);

    localparam INIT_FILE =
        "../sw/v4_image.hex";

    // 板级时钟输入只能经过一个输入缓冲。clk100 同时供顶层逻辑、音频和
    // Clock Wizard 使用，避免 CLK100MHZ 一路进 IBUF、一路直连触发器。
    wire clk100;
    IBUF u_clk100_ibuf (
        .I(CLK100MHZ),
        .O(clk100)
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
    // 25 MHz CPU 时钟 + 独立 40 MHz 像素时钟。
    //----------------------------------------------------------------------
    wire clk25;
    wire mmcm_locked;
    wire pixel_clk;
    wire pixel_locked;

    clk_wiz_25MHZ u_clk_wiz (
        .clk_in1 (clk100),
        .reset   (1'b0),
        .clk_out1(clk25),
        .locked  (mmcm_locked)
    );
    vga_clk_40 u_vga_clk (
        .clk100(clk100), .clk40(pixel_clk), .locked(pixel_locked)
    );

    //----------------------------------------------------------------------
    // 复位：异步置位，在 25 MHz 和 40 MHz 时钟域分别同步释放。
    //----------------------------------------------------------------------
    wire arst_n = ~btn_db & mmcm_locked & pixel_locked;

    reg [2:0] rst_sync = 3'b000;
    always @(posedge clk25 or negedge arst_n) begin
        if (!arst_n) rst_sync <= 3'b000;
        else         rst_sync <= {rst_sync[1:0], 1'b1};
    end

    wire core_rst = ~rst_sync[2];      // 核内用高有效 rst
    reg [2:0] pixel_rst_sync = 3'b000;
    always @(posedge pixel_clk or negedge arst_n) begin
        if (!arst_n) pixel_rst_sync <= 3'b000;
        else pixel_rst_sync <= {pixel_rst_sync[1:0], 1'b1};
    end
    wire pixel_rst = ~pixel_rst_sync[2];

    //----------------------------------------------------------------------
    // v4 核心
    //----------------------------------------------------------------------
    wire [3:0]  audio_note_data;
    wire        audio_note_valid;
    wire [2:0]  audio_volume;
    wire [31:0] audio_hold_cycles;

    lab11_core_v4 #(.INIT_FILE(INIT_FILE)) u_core (
        .clk25        (clk25),
        .pixel_clk    (pixel_clk),
        .pixel_rst    (pixel_rst),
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
        .audio_note_data(audio_note_data),
        .audio_note_valid(audio_note_valid),
        .audio_volume (audio_volume),
        .audio_hold_cycles(audio_hold_cycles)
    );

    // CPU 通过 0x006 MMIO 写音符编号；音频硬件不识别键盘或 ASCII。
    // 100 MHz 域产生 48 kHz 正弦样本和 390.625 kHz PWM。
    audio_piano u_audio (
        .ctrl_clk    (clk25),
        .ctrl_rst    (core_rst),
        .note_data   (audio_note_data),
        .note_valid  (audio_note_valid),
        .volume_level(audio_volume),
        .hold_cycles (audio_hold_cycles),
        .audio_clk  (clk100),
        .audio_rst  (btn_db | ~mmcm_locked),
        .aud_pwm    (aud_pwm),
        .aud_sd     (aud_sd)
    );

endmodule
