`timescale 1ns / 1ps
//==========================================================================
// Nexys A7-100T board top. The build script supplies both memory paths.
//==========================================================================
module lab11_top #(
    parameter INIT_FILE = "sw/v4_image.hex",
    parameter FONT_FILE = "rtl/font.hex"
) (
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
    input  wire [15:0] sw,
    output wire [15:0] led,
    output wire [7:0]  seven_seg,
    output wire [7:0]  an,
    output wire aud_pwm, aud_sd,
    input wire sd_cd_n, sd_miso,
    output wire sd_reset, sd_cs_n, sd_sck, sd_mosi,
    output wire [12:0] ddr2_addr,
    output wire [2:0] ddr2_ba,
    output wire ddr2_cas_n, ddr2_ras_n, ddr2_we_n,
    output wire [0:0] ddr2_ck_p, ddr2_ck_n, ddr2_cke, ddr2_cs_n, ddr2_odt,
    output wire [1:0] ddr2_dm,
    inout wire [15:0] ddr2_dq,
    inout wire [1:0] ddr2_dqs_p, ddr2_dqs_n,
    output wire qspi_mosi, qspi_csn, qspi_wp_n, qspi_hold_n,
    input wire qspi_miso
);

    //----------------------------------------------------------------------
    // BTNC 消抖：2 拍同步 + 稳定 2^20 拍（≈10.5 ms @100MHz）
    //----------------------------------------------------------------------
    (* ASYNC_REG = "TRUE" *) reg [1:0] btn_sync = 2'b00;
    reg        btn_db   = 1'b0;
    reg [19:0] btn_cnt  = 20'd0;
    wire clk100_pin, clk100;
    IBUF u_clk_pin (.I(CLK100MHZ), .O(clk100_pin));
    BUFG u_clk_buf (.I(clk100_pin), .O(clk100));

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
    wire clk25, clk200;
    wire mmcm_locked;

    clk_wiz_25MHZ u_clk_wiz (
        .clk_in1 (clk100),
        .reset   (1'b0),
        .clk_out1(clk25),
        .clk_out2(clk200),
        .locked  (mmcm_locked)
    );

    //----------------------------------------------------------------------
    // 复位：异步置位 / 同步释放（消费者全在 clk25 域）
    //----------------------------------------------------------------------
    wire arst_n = ~btn_db & mmcm_locked;

    // Give the MIG reset synchronizer one registered reset source.
    (* ASYNC_REG = "TRUE" *) reg [1:0] mig_lock_sync = 2'b00;
    reg mig_sys_rst_n = 1'b0;
    always @(posedge clk100) begin
        mig_lock_sync <= {mig_lock_sync[0], mmcm_locked};
        mig_sys_rst_n <= mig_lock_sync[1] && !btn_db;
    end

    (* ASYNC_REG = "TRUE" *) reg [2:0] rst_sync = 3'b000;
    always @(posedge clk25 or negedge arst_n) begin
        if (!arst_n) rst_sync <= 3'b000;
        else         rst_sync <= {rst_sync[1:0], 1'b1};
    end

    wire core_rst = ~rst_sync[2];      // 核内用高有效 rst
    (* ASYNC_REG = "TRUE" *) reg [1:0] audio_reset_sync = 2'b00;
    always @(posedge clk100 or negedge arst_n) begin
        if (!arst_n) audio_reset_sync <= 2'b00;
        else audio_reset_sync <= {audio_reset_sync[0], 1'b1};
    end

    //----------------------------------------------------------------------
    // v4 核心
    //----------------------------------------------------------------------
    wire storage_req, storage_flash, storage_write;
    wire [31:0] storage_addr, storage_wdata;
    wire [3:0] storage_mask;
    wire ddr_ready, flash_ready, ddr_done, flash_done;
    wire [31:0] ddr_rdata, flash_rdata;
    wire [1:0] ddr_resp;
    wire [3:0] audio_note_data;
    wire audio_note_valid, audio_pwm_logic;
    wire [2:0] audio_volume;
    wire [31:0] audio_hold_cycles;

    audio_piano u_audio (
        .ctrl_clk(clk25), .ctrl_rst(core_rst), .note_data(audio_note_data),
        .note_valid(audio_note_valid), .volume_level(audio_volume), .hold_cycles(audio_hold_cycles),
        .audio_clk(clk100), .audio_rst(!audio_reset_sync[1]),
        .aud_pwm(audio_pwm_logic), .aud_sd(aud_sd)
    );
    // Digilent's analog output filter has a pull-up to its own clean rail.
    assign aud_pwm = audio_pwm_logic ? 1'bz : 1'b0;

    ddr_port u_ddr (
        .clk(clk25), .rst(core_rst), .clk200(clk200), .sys_rst_n(mig_sys_rst_n),
        .req(storage_req && !storage_flash), .write_req(storage_write),
        .addr(storage_addr[26:0]), .wdata(storage_wdata), .mask(storage_mask),
        .done(ddr_done), .ready(ddr_ready), .rdata(ddr_rdata), .resp(ddr_resp),
        .ddr2_addr(ddr2_addr), .ddr2_ba(ddr2_ba),
        .ddr2_ras_n(ddr2_ras_n), .ddr2_cas_n(ddr2_cas_n), .ddr2_we_n(ddr2_we_n),
        .ddr2_ck_p(ddr2_ck_p), .ddr2_ck_n(ddr2_ck_n), .ddr2_cke(ddr2_cke),
        .ddr2_cs_n(ddr2_cs_n), .ddr2_dm(ddr2_dm), .ddr2_odt(ddr2_odt),
        .ddr2_dq(ddr2_dq), .ddr2_dqs_p(ddr2_dqs_p), .ddr2_dqs_n(ddr2_dqs_n)
    );

    wire eos, flash_sck;
    (* ASYNC_REG = "TRUE" *) reg [1:0] eos_sync = 2'b00;
    reg [5:0] flash_init_count;
    always @(posedge clk25) begin
        if (core_rst) begin
            eos_sync <= 2'b00;
            flash_init_count <= 6'd0;
        end else begin
            eos_sync <= {eos_sync[0], eos};
            if (eos_sync[1] && !flash_ready) flash_init_count <= flash_init_count + 1'b1;
        end
    end
    // Clock the startup routing with CS high before issuing the first SPI command.
    assign flash_ready = flash_init_count[5];
    assign qspi_wp_n = 1'b1;
    assign qspi_hold_n = 1'b1;

    STARTUPE2 #(.PROG_USR("FALSE")) u_startup (
        .CFGCLK(), .CFGMCLK(), .EOS(eos), .PREQ(),
        .CLK(1'b0), .GSR(1'b0), .GTS(1'b0), .KEYCLEARB(1'b1), .PACK(1'b0),
        .USRCCLKO(flash_ready ? flash_sck : flash_init_count[1]), .USRCCLKTS(1'b0),
        .USRDONEO(1'b1), .USRDONETS(1'b1)
    );
    spi_flash_reader u_flash (
        .clk(clk25), .rst(core_rst), .ready(flash_ready), .req(storage_req && storage_flash),
        .read_id(storage_addr == 32'h3100_0000), .addr(storage_addr[23:0]),
        .done(flash_done), .rdata(flash_rdata), .cs_n(qspi_csn),
        .sck(flash_sck), .mosi(qspi_mosi), .miso(qspi_miso)
    );

    lab11_core_v4 #(.INIT_FILE(INIT_FILE), .FONT_FILE(FONT_FILE)) u_core (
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
        .sw           (sw),
        .led          (led),
        .seven_seg    (seven_seg),
        .an           (an),
        .audio_note_data(audio_note_data), .audio_note_valid(audio_note_valid),
        .audio_volume(audio_volume), .audio_hold_cycles(audio_hold_cycles),
        .sd_cd_n(sd_cd_n), .sd_miso(sd_miso), .sd_reset(sd_reset),
        .sd_cs_n(sd_cs_n), .sd_sck(sd_sck), .sd_mosi(sd_mosi),
        .storage_req(storage_req), .storage_flash(storage_flash), .storage_write(storage_write),
        .storage_addr(storage_addr), .storage_wdata(storage_wdata), .storage_mask(storage_mask),
        .storage_done(storage_flash ? flash_done : ddr_done),
        .storage_rdata(storage_flash ? flash_rdata : ddr_rdata),
        .storage_resp(storage_flash ? 2'b00 : ddr_resp),
        .storage_status({flash_ready, ddr_ready})
    );

endmodule
