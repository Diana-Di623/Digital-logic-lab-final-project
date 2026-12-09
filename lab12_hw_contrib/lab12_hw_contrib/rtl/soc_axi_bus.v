`timescale 1ns / 1ps
`default_nettype none

// One CPU master, one independent AXI4-Lite slave per device.
// The first ten slots are fixed. Additional slots decode pages 00C onward.
module soc_axi_bus #(
    parameter integer DEVICE_COUNT = 10
) (
    input wire clk, rst,
    input wire req, req_write, retire,
    input wire [31:0] req_addr, req_data,
    input wire [3:0] req_strb,
    output wire done,
    output wire [31:0] read_data,
    output wire [1:0] response,
    output wire [DEVICE_COUNT-1:0] wr_pending, rd_pending,
    output wire [DEVICE_COUNT-1:0] wr_commit, rd_commit,
    output wire [32*DEVICE_COUNT-1:0] wr_addr, wr_data, rd_addr,
    output wire [4*DEVICE_COUNT-1:0] wr_mask,
    input wire [DEVICE_COUNT-1:0] wr_complete, rd_complete,
    input wire [2*DEVICE_COUNT-1:0] wr_response, rd_response,
    input wire [32*DEVICE_COUNT-1:0] rd_data
);
    wire [31:0] awaddr, araddr, wdata, rdata;
    wire [2:0] awprot, arprot;
    wire [3:0] wstrb;
    wire [1:0] bresp, rresp;
    wire awvalid, awready, wvalid, wready, bvalid, bready;
    wire arvalid, arready, rvalid, rready;
    axi_lite_master u_master (
        .clk(clk), .rst(rst), .req(req), .req_write(req_write),
        .req_addr(req_addr), .req_data(req_data), .req_strb(req_strb),
        .retire(retire), .done(done), .read_data(read_data), .response(response),
        .m_awaddr(awaddr), .m_awprot(awprot), .m_awvalid(awvalid), .m_awready(awready),
        .m_wdata(wdata), .m_wstrb(wstrb), .m_wvalid(wvalid), .m_wready(wready),
        .m_bresp(bresp), .m_bvalid(bvalid), .m_bready(bready),
        .m_araddr(araddr), .m_arprot(arprot), .m_arvalid(arvalid), .m_arready(arready),
        .m_rdata(rdata), .m_rresp(rresp), .m_rvalid(rvalid), .m_rready(rready)
    );

    localparam integer SEL_WIDTH = $clog2(DEVICE_COUNT + 1);
    localparam [SEL_WIDTH-1:0] UNMAPPED = DEVICE_COUNT;
    function [SEL_WIDTH-1:0] target(input [31:0] address);
        integer slot;
        begin
            if (address[31:27] == 5'b10000) slot = 5;
            else if (address[31:24] == 8'h30 || address == 32'h3100_0000) slot = 6;
            else begin
                case (address[31:20])
                    12'h002: slot = 0;
                    12'h003: slot = 1;
                    12'h004: slot = 2;
                    12'h005: slot = 3;
                    12'h007, 12'h008, 12'h00A: slot = 4;
                    12'h006: slot = 7;
                    12'h009: slot = 8;
                    12'h00B: slot = 9;
                    default: slot = (address[31:20] >= 12'h00C && address[31:20] < 12'h100)
                                    ? address[31:20] - 2 : DEVICE_COUNT;
                endcase
            end
            target = slot < DEVICE_COUNT ? slot[SEL_WIDTH-1:0] : UNMAPPED;
        end
    endfunction

    localparam CAPTURE = 2'd0, FORWARD = 2'd1, RESPONSE = 2'd2;
    reg [1:0] w_state, r_state;
    reg [SEL_WIDTH-1:0] write_sel, read_sel;
    reg [31:0] saved_awaddr, saved_wdata, saved_araddr;
    reg [3:0] saved_wstrb;
    reg got_aw, got_w;
    wire [DEVICE_COUNT-1:0] aw_accept, w_accept, ar_accept;
    wire [DEVICE_COUNT-1:0] dev_bvalid, dev_rvalid;
    wire [2*DEVICE_COUNT-1:0] dev_bresp, dev_rresp;
    wire [32*DEVICE_COUNT-1:0] dev_rdata;

    assign awready = (w_state == CAPTURE) && !got_aw;
    assign wready = (w_state == CAPTURE) && !got_w;
    assign arready = (r_state == CAPTURE);
    assign bvalid = (w_state == RESPONSE) && (write_sel == UNMAPPED || dev_bvalid[write_sel]);
    assign bresp = (write_sel == UNMAPPED) ? 2'b11 : dev_bresp[2*write_sel +: 2];
    assign rvalid = (r_state == RESPONSE) && (read_sel == UNMAPPED || dev_rvalid[read_sel]);
    assign rresp = (read_sel == UNMAPPED) ? 2'b11 : dev_rresp[2*read_sel +: 2];
    assign rdata = (read_sel == UNMAPPED) ? 32'd0 : dev_rdata[32*read_sel +: 32];

    always @(posedge clk) begin
        if (rst) begin
            w_state <= CAPTURE;
            r_state <= CAPTURE;
            write_sel <= UNMAPPED;
            read_sel <= UNMAPPED;
            saved_awaddr <= 32'd0;
            saved_araddr <= 32'd0;
            saved_wdata <= 32'd0;
            saved_wstrb <= 4'd0;
            got_aw <= 1'b0;
            got_w <= 1'b0;
        end else begin
            case (w_state)
                CAPTURE: begin
                    if (awvalid && awready) begin
                        saved_awaddr <= awaddr;
                        write_sel <= target(awaddr);
                        got_aw <= 1'b1;
                    end
                    if (wvalid && wready) begin
                        saved_wdata <= wdata;
                        saved_wstrb <= wstrb;
                        got_w <= 1'b1;
                    end
                    if (got_aw && got_w) w_state <= FORWARD;
                end
                FORWARD: begin
                    if (write_sel == UNMAPPED || aw_accept[write_sel]) got_aw <= 1'b0;
                    if (write_sel == UNMAPPED || w_accept[write_sel]) got_w <= 1'b0;
                    if (write_sel == UNMAPPED ||
                        ((!got_aw || aw_accept[write_sel]) && (!got_w || w_accept[write_sel])))
                        w_state <= RESPONSE;
                end
                RESPONSE: if (bready && bvalid) w_state <= CAPTURE;
                default: w_state <= CAPTURE;
            endcase
            case (r_state)
                CAPTURE: if (arvalid) begin
                    saved_araddr <= araddr;
                    read_sel <= target(araddr);
                    r_state <= FORWARD;
                end
                FORWARD: if (read_sel == UNMAPPED || ar_accept[read_sel]) r_state <= RESPONSE;
                RESPONSE: if (rready && rvalid) r_state <= CAPTURE;
                default: r_state <= CAPTURE;
            endcase
        end
    end

    genvar i;
    generate for (i=0; i<DEVICE_COUNT; i=i+1) begin : slaves
        axi_lite_device u_device (
            .clk(clk), .rst(rst),
            .awaddr(saved_awaddr), .awvalid(w_state == FORWARD && write_sel == i && got_aw),
            .awready(aw_accept[i]),
            .wdata(saved_wdata), .wstrb(saved_wstrb),
            .wvalid(w_state == FORWARD && write_sel == i && got_w), .wready(w_accept[i]),
            .bresp(dev_bresp[2*i +: 2]), .bvalid(dev_bvalid[i]),
            .bready(w_state == RESPONSE && write_sel == i && bready),
            .araddr(saved_araddr), .arvalid(r_state == FORWARD && read_sel == i),
            .arready(ar_accept[i]),
            .rdata(dev_rdata[32*i +: 32]), .rresp(dev_rresp[2*i +: 2]),
            .rvalid(dev_rvalid[i]), .rready(r_state == RESPONSE && read_sel == i && rready),
            .wr_pending(wr_pending[i]), .wr_commit(wr_commit[i]),
            .wr_addr(wr_addr[32*i +: 32]), .wr_data(wr_data[32*i +: 32]),
            .wr_mask(wr_mask[4*i +: 4]), .wr_complete(wr_complete[i]), .wr_response(wr_response[2*i +: 2]),
            .rd_pending(rd_pending[i]), .rd_commit(rd_commit[i]), .rd_addr(rd_addr[32*i +: 32]),
            .rd_complete(rd_complete[i]), .rd_data(rd_data[32*i +: 32]), .rd_response(rd_response[2*i +: 2])
        );
    end endgenerate
endmodule

// A slave keeps an accepted address/data pair until its device completes.
module axi_lite_device (
    input wire clk, rst,
    input wire [31:0] awaddr, wdata, araddr,
    input wire [3:0] wstrb,
    input wire awvalid, wvalid, bready, arvalid, rready,
    output wire awready, wready, arready,
    output reg bvalid, rvalid,
    output reg [1:0] bresp, rresp,
    output reg [31:0] rdata,

    output wire wr_pending, wr_commit, rd_commit,
    output reg rd_pending,
    output reg [31:0] wr_addr, wr_data, rd_addr,
    output reg [3:0] wr_mask,
    input wire wr_complete, rd_complete,
    input wire [1:0] wr_response, rd_response,
    input wire [31:0] rd_data
);
    reg got_aw, got_w;
    assign awready = !got_aw && !bvalid;
    assign wready = !got_w && !bvalid;
    assign arready = !rd_pending && !rvalid;
    assign wr_pending = got_aw && got_w;
    assign wr_commit = !rst && wr_pending && wr_complete;
    assign rd_commit = !rst && rd_pending && rd_complete;

    always @(posedge clk) begin
        if (rst) begin
            got_aw <= 0;
            got_w <= 0;
            rd_pending <= 0;
            bvalid <= 0;
            rvalid <= 0;
            bresp <= 0;
            rresp <= 0;
            rdata <= 0;
            wr_addr <= 0;
            rd_addr <= 0;
            wr_data <= 0;
            wr_mask <= 0;
        end else begin
            if (awvalid && awready) begin
                got_aw <= 1;
                wr_addr <= awaddr;
            end
            if (wvalid && wready) begin
                got_w <= 1;
                wr_data <= wdata;
                wr_mask <= wstrb;
            end
            if (wr_commit) begin
                got_aw <= 0;
                got_w <= 0;
                bvalid <= 1;
                bresp <= wr_response;
            end else if (bready) bvalid <= 0;

            if (arvalid && arready) begin
                rd_addr <= araddr;
                rd_pending <= 1;
            end
            if (rd_commit) begin
                rd_pending <= 0;
                rvalid <= 1;
                rdata <= rd_data;
                rresp <= rd_response;
            end else if (rready) rvalid <= 0;
        end
    end
endmodule
`default_nettype wire
