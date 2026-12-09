`timescale 1ns / 1ps
`default_nettype none

module ddr_port (
    input wire clk, rst, clk200, sys_rst_n,
    input wire req, write_req,
    input wire [26:0] addr,
    input wire [31:0] wdata,
    input wire [3:0] mask,
    output wire done, ready,
    output wire [31:0] rdata,
    output wire [1:0] resp,
    output wire [12:0] ddr2_addr,
    output wire [2:0] ddr2_ba,
    output wire ddr2_cas_n, ddr2_ras_n, ddr2_we_n,
    output wire [0:0] ddr2_ck_p, ddr2_ck_n, ddr2_cke, ddr2_cs_n, ddr2_odt,
    output wire [1:0] ddr2_dm,
    inout wire [15:0] ddr2_dq,
    inout wire [1:0] ddr2_dqs_p, ddr2_dqs_n
);
    wire ui_clk, ui_reset, calibrated;
    (* ASYNC_REG = "TRUE" *) reg [1:0] ui_rst_sync = 2'b11;
    wire ui_async_reset = ui_reset || !sys_rst_n;
    always @(posedge ui_clk or posedge ui_async_reset) begin
        if (ui_async_reset) ui_rst_sync <= 2'b11;
        else ui_rst_sync <= {ui_rst_sync[0], 1'b0};
    end
    wire ui_rst = ui_rst_sync[1];
    (* ASYNC_REG = "TRUE" *) reg [1:0] calib_sync;
    always @(posedge clk) begin
        if (rst) calib_sync <= 2'b00;
        else calib_sync <= {calib_sync[0], calibrated};
    end
    // Keep each FIFO reset asserted until both clocks are running.
    reg cpu_fifo_rst = 1'b1;
    reg ui_fifo_rst = 1'b1;
    always @(posedge clk) cpu_fifo_rst <= rst || !calib_sync[1];
    always @(posedge ui_clk) ui_fifo_rst <= ui_rst || !calibrated;

    wire [63:0] command;
    wire [33:0] result;
    wire cfull, cempty, cwb, crb, rfull, rempty, rwb, rrb;
    wire response_valid, response_read;
    wire [33:0] result_ui;
    reg sent;
    assign ready = calib_sync[1] && !cpu_fifo_rst && !cwb && !rrb;
    wire start = !rst && req && ready && !sent && !cfull;
    wire get_result = !rst && sent && !rempty && !rrb;
    assign done = !rst && req && (get_result || (!sent && !ready));
    assign rdata = get_result ? result[31:0] : 32'd0;
    assign resp = get_result ? result[33:32] : 2'b10;
    always @(posedge clk) begin
        if (rst) sent <= 0;
        else if (start) sent <= 1;
        else if (get_result) sent <= 0;
    end

    async_word_fifo #(.WIDTH(64)) commands (
        .reset_wr(cpu_fifo_rst), .wr_clk(clk), .rd_clk(ui_clk),
        .push(start), .pop(response_read), .din({write_req, addr, wdata, mask}),
        .dout(command), .full(cfull), .empty(cempty), .wr_busy(cwb), .rd_busy(crb)
    );
    async_word_fifo #(.WIDTH(34)) responses (
        .reset_wr(ui_fifo_rst), .wr_clk(ui_clk), .rd_clk(clk),
        .push(response_valid), .pop(get_result), .din(result_ui), .dout(result),
        .full(rfull), .empty(rempty), .wr_busy(rwb), .rd_busy(rrb)
    );

    localparam IDLE=3'd0, SEND_WRITE=3'd1, WAIT_B=3'd2, SEND_READ=3'd3, WAIT_R=3'd4;
    reg [2:0] state;
    reg aw_pending, w_pending, upper_word;
    reg [26:0] beat_addr;
    reg [63:0] beat_data;
    reg [7:0] beat_mask;
    wire awready, wready, bvalid, arready, rvalid, rlast;
    wire [1:0] bresp, rresp;
    wire [63:0] mig_rdata;
    wire [26:0] cmd_addr = command[62:36];
    wire can_reply = !ui_rst && !ui_fifo_rst && !rfull && !rwb;
    wire bready = state == WAIT_B && can_reply;
    wire rready = state == WAIT_R && can_reply;

    assign response_read = !ui_rst && calibrated && state == IDLE && !crb && !cempty;
    assign response_valid = (bready && bvalid) || (rready && rvalid && rlast);
    assign result_ui = (state == WAIT_B) ? {bresp, 32'd0} :
                      {rresp, upper_word ? mig_rdata[63:32] : mig_rdata[31:0]};

    always @(posedge ui_clk) begin
        if (ui_rst) begin
            state <= IDLE;
            aw_pending <= 0;
            w_pending <= 0;
            upper_word <= 0;
            beat_addr <= 0;
            beat_data <= 0;
            beat_mask <= 0;
        end else begin
            case (state)
                IDLE: if (response_read) begin
                    beat_addr <= {cmd_addr[26:3], 3'b000};
                    upper_word <= cmd_addr[2];
                    if (command[63]) begin
                        beat_data <= {2{command[35:4]}};
                        beat_mask <= cmd_addr[2] ? {command[3:0], 4'd0} : {4'd0, command[3:0]};
                        aw_pending <= 1;
                        w_pending <= 1;
                        state <= SEND_WRITE;
                    end else state <= SEND_READ;
                end
                SEND_WRITE: begin
                    if (awready) aw_pending <= 0;
                    if (wready) w_pending <= 0;
                    if ((!aw_pending || awready) && (!w_pending || wready)) state <= WAIT_B;
                end
                WAIT_B: if (bready && bvalid) state <= IDLE;
                SEND_READ: if (arready) state <= WAIT_R;
                WAIT_R: if (rready && rvalid && rlast) state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end

    lab12_mig u_mig (
        .sys_clk_i(clk200), .sys_rst(sys_rst_n),
        .ui_clk(ui_clk), .ui_clk_sync_rst(ui_reset), .aresetn(!ui_rst),
        .init_calib_complete(calibrated), .mmcm_locked(),
        .app_sr_req(1'b0), .app_ref_req(1'b0), .app_zq_req(1'b0),
        .app_sr_active(), .app_ref_ack(), .app_zq_ack(),
        .ddr2_addr(ddr2_addr), .ddr2_ba(ddr2_ba),
        .ddr2_ras_n(ddr2_ras_n), .ddr2_cas_n(ddr2_cas_n), .ddr2_we_n(ddr2_we_n),
        .ddr2_ck_p(ddr2_ck_p), .ddr2_ck_n(ddr2_ck_n), .ddr2_cke(ddr2_cke),
        .ddr2_cs_n(ddr2_cs_n), .ddr2_dm(ddr2_dm), .ddr2_odt(ddr2_odt),
        .ddr2_dq(ddr2_dq), .ddr2_dqs_p(ddr2_dqs_p), .ddr2_dqs_n(ddr2_dqs_n),
        .s_axi_awid(6'd0), .s_axi_awaddr(beat_addr), .s_axi_awlen(8'd0),
        .s_axi_awsize(3'd3), .s_axi_awburst(2'b01), .s_axi_awlock(1'b0),
        .s_axi_awcache(4'b0011), .s_axi_awprot(3'd0), .s_axi_awqos(4'd0),
        .s_axi_awvalid(state == SEND_WRITE && aw_pending), .s_axi_awready(awready),
        .s_axi_wdata(beat_data), .s_axi_wstrb(beat_mask), .s_axi_wlast(1'b1),
        .s_axi_wvalid(state == SEND_WRITE && w_pending), .s_axi_wready(wready),
        .s_axi_bid(), .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
        .s_axi_arid(6'd0), .s_axi_araddr(beat_addr), .s_axi_arlen(8'd0),
        .s_axi_arsize(3'd3), .s_axi_arburst(2'b01), .s_axi_arlock(1'b0),
        .s_axi_arcache(4'b0011), .s_axi_arprot(3'd0), .s_axi_arqos(4'd0),
        .s_axi_arvalid(state == SEND_READ), .s_axi_arready(arready),
        .s_axi_rid(), .s_axi_rdata(mig_rdata), .s_axi_rresp(rresp), .s_axi_rlast(rlast),
        .s_axi_rvalid(rvalid), .s_axi_rready(rready)
    );
endmodule
`default_nettype wire
