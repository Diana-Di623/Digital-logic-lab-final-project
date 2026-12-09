`timescale 1ns/1ps
// Functional models for Icarus only. These modules are not synthesis sources.
module IBUF (input wire I, output wire O);
    assign O = I;
endmodule
module BUFG (input wire I, output wire O);
    assign O = I;
endmodule
// The FIFO model checks data ordering; it does not model clock-crossing delays.
module xpm_fifo_async #(
    parameter CDC_SYNC_STAGES=2, DOUT_RESET_VALUE="0", ECC_MODE="no_ecc",
    parameter FIFO_MEMORY_TYPE="distributed", FIFO_READ_LATENCY=0, FIFO_WRITE_DEPTH=16,
    parameter FULL_RESET_VALUE=1, PROG_EMPTY_THRESH=5, PROG_FULL_THRESH=11,
    parameter RD_DATA_COUNT_WIDTH=1, READ_DATA_WIDTH=64, READ_MODE="fwft",
    parameter RELATED_CLOCKS=0, USE_ADV_FEATURES="0000", WRITE_DATA_WIDTH=64,
    parameter WR_DATA_COUNT_WIDTH=1
)(
    input wire rst, wr_clk, rd_clk, wr_en, rd_en,
    input wire [WRITE_DATA_WIDTH-1:0] din,
    output wire [READ_DATA_WIDTH-1:0] dout,
    output wire full, empty, wr_rst_busy, rd_rst_busy,
    input wire sleep, injectdbiterr, injectsbiterr,
    output wire almost_empty, almost_full, data_valid, dbiterr, overflow,
    output wire prog_empty, prog_full, rd_data_count, sbiterr, underflow,
    output wire wr_ack, wr_data_count
);
    reg [WRITE_DATA_WIDTH-1:0] data [0:FIFO_WRITE_DEPTH-1];
    integer sent = 0;
    integer consumed = 0;
    assign full = (sent - consumed == FIFO_WRITE_DEPTH);
    assign empty = (sent == consumed);
    assign wr_rst_busy = rst;
    assign rd_rst_busy = rst;
    assign dout = empty ? 0 : data[consumed % FIFO_WRITE_DEPTH];
    always @(posedge wr_clk or posedge rst) begin
        if (rst) sent <= 0;
        else if (wr_en) begin
            if (full) $fatal(1, "FIFO overflow");
            data[sent % FIFO_WRITE_DEPTH] <= din;
            sent <= sent + 1;
        end
    end
    always @(posedge rd_clk or posedge rst) begin
        if (rst) consumed <= 0;
        else if (rd_en) begin
            if (empty) $fatal(1, "FIFO underflow");
            consumed <= consumed + 1;
        end
    end
endmodule

module clk_wiz_25MHZ (
    input wire clk_in1, reset,
    output wire clk_out1, clk_out2, locked
);
    reg [1:0] count = 0;
    reg clk200 = 0;
    always #2.5 clk200 = ~clk200;
    always @(posedge clk_in1) count <= reset ? 0 : count + 1'b1;
    assign clk_out1 = count[1];
    assign clk_out2 = clk200;
    assign locked = !reset;
endmodule

module STARTUPE2 #(parameter PROG_USR="FALSE") (
    output wire CFGCLK, CFGMCLK, EOS, PREQ,
    input wire CLK, GSR, GTS, KEYCLEARB, PACK,
    input wire USRCCLKO, USRCCLKTS, USRDONEO, USRDONETS
);
    assign EOS = 1;
endmodule

module lab12_mig (
    input wire sys_rst,
    inout wire [15:0] ddr2_dq,
    inout wire [1:0] ddr2_dqs_p,
    inout wire [1:0] ddr2_dqs_n,
    output wire [12:0] ddr2_addr,
    output wire [2:0] ddr2_ba,
    output wire ddr2_ras_n,
    output wire ddr2_cas_n,
    output wire ddr2_we_n,
    output wire [0:0] ddr2_ck_p,
    output wire [0:0] ddr2_ck_n,
    output wire [0:0] ddr2_cke,
    output wire [0:0] ddr2_cs_n,
    output wire [1:0] ddr2_dm,
    output wire [0:0] ddr2_odt,
    output wire ui_clk_sync_rst,
    output wire ui_clk,
    input wire [5:0] s_axi_awid,
    input wire [26:0] s_axi_awaddr,
    input wire [7:0] s_axi_awlen,
    input wire [2:0] s_axi_awsize,
    input wire [1:0] s_axi_awburst,
    input wire s_axi_awlock,
    input wire [3:0] s_axi_awcache,
    input wire [2:0] s_axi_awprot,
    input wire [3:0] s_axi_awqos,
    input wire s_axi_awvalid,
    output wire s_axi_awready,
    input wire [63:0] s_axi_wdata,
    input wire [7:0] s_axi_wstrb,
    input wire s_axi_wlast,
    input wire s_axi_wvalid,
    output wire s_axi_wready,
    input wire s_axi_bready,
    output wire [5:0] s_axi_bid,
    output wire [1:0] s_axi_bresp,
    output wire s_axi_bvalid,
    input wire [5:0] s_axi_arid,
    input wire [26:0] s_axi_araddr,
    input wire [7:0] s_axi_arlen,
    input wire [2:0] s_axi_arsize,
    input wire [1:0] s_axi_arburst,
    input wire s_axi_arlock,
    input wire [3:0] s_axi_arcache,
    input wire [2:0] s_axi_arprot,
    input wire [3:0] s_axi_arqos,
    input wire s_axi_arvalid,
    output wire s_axi_arready,
    input wire s_axi_rready,
    output wire [5:0] s_axi_rid,
    output wire [63:0] s_axi_rdata,
    output wire [1:0] s_axi_rresp,
    output wire s_axi_rlast,
    output wire s_axi_rvalid,
    output wire mmcm_locked,
    input wire sys_clk_i,
    output wire init_calib_complete,
    input wire aresetn,
    input wire app_sr_req,
    input wire app_ref_req,
    input wire app_zq_req,
    output wire app_sr_active,
    output wire app_ref_ack,
    output wire app_zq_ack
);
    reg mem_clk = 0;
    always #6.154 mem_clk = ~mem_clk;
    reg [7:0] delay_count = 0;
    assign ui_clk = mem_clk;
    assign mmcm_locked = sys_rst;
    assign ui_clk_sync_rst = !sys_rst || delay_count < 10;
    assign init_calib_complete = delay_count >= 40;
    always @(posedge ui_clk) begin
        if (!sys_rst) delay_count <= 0;
        else if (!init_calib_complete) delay_count <= delay_count + 1'b1;
    end

    reg got_aw = 0, got_w = 0, bvalid = 0, rvalid = 0;
    reg [26:0] awaddr;
    reg [63:0] wdata, rdata;
    reg [7:0] wstrb;
    reg [63:0] memory [0:511];
    integer i, writes = 0, reads = 0;
    assign s_axi_awready = init_calib_complete && !got_aw && !bvalid;
    assign s_axi_wready = init_calib_complete && !got_w && !bvalid;
    assign s_axi_arready = init_calib_complete && !rvalid;
    assign s_axi_bvalid = bvalid;
    assign s_axi_rvalid = rvalid;
    assign s_axi_bresp = 0;
    assign s_axi_rresp = 0;
    assign s_axi_bid = 0;
    assign s_axi_rid = 0;
    assign s_axi_rlast = 1;
    assign s_axi_rdata = rdata;

    function [8:0] index(input [26:0] addr);
        index = {addr[26:25], addr[9:3]};
    endfunction

    always @(posedge ui_clk) begin
        if (!aresetn) begin
            got_aw <= 0;
            got_w <= 0;
            bvalid <= 0;
            rvalid <= 0;
        end else begin
            if (s_axi_awvalid && s_axi_awready) begin
                case (s_axi_awaddr)
                    27'h0000100, 27'h4000100, 27'h7fffff8: ;
                    default: $fatal(1,"unexpected MIG write address %h", s_axi_awaddr);
                endcase
                if (s_axi_awsize != 3 || s_axi_awlen != 0)
                    $fatal(1, "incorrect MIG store beat");
                awaddr <= s_axi_awaddr;
                got_aw <= 1;
            end
            if (s_axi_wvalid && s_axi_wready) begin
                if (!s_axi_wlast) $fatal(1, "missing WLAST");
                wdata <= s_axi_wdata;
                wstrb <= s_axi_wstrb;
                got_w <= 1;
            end
            if (got_aw && got_w) begin
                got_aw <= 0;
                got_w <= 0;
                bvalid <= 1;
                writes <= writes + 1;
                for (i=0; i<8; i=i+1) begin
                    if (wstrb[i]) memory[index(awaddr)][i*8 +: 8] <= wdata[i*8 +: 8];
                end
            end else if (s_axi_bready) bvalid <= 0;
            if (s_axi_arvalid && s_axi_arready) begin
                if (s_axi_arsize != 3 || s_axi_arlen != 0 || s_axi_araddr[2:0] != 0)
                    $fatal(1, "incorrect MIG read beat");
                rdata <= memory[index(s_axi_araddr)];
                rvalid <= 1;
                reads <= reads + 1;
            end else if (s_axi_rready) rvalid <= 0;
        end
    end
endmodule
