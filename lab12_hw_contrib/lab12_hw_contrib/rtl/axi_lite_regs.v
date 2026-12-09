`timescale 1ns / 1ps
`default_nettype none

// AXI4-Lite slave for a register bank with combinational reads.
module axi_lite_regs (
    input  wire        clk,
    input  wire        rst,
    input  wire [31:0] s_awaddr,
    input  wire [2:0]  s_awprot,
    input  wire        s_awvalid,
    output wire        s_awready,
    input  wire [31:0] s_wdata,
    input  wire [3:0]  s_wstrb,
    input  wire        s_wvalid,
    output wire        s_wready,
    output reg  [1:0]  s_bresp,
    output reg         s_bvalid,
    input  wire        s_bready,
    input  wire [31:0] s_araddr,
    input  wire [2:0]  s_arprot,
    input  wire        s_arvalid,
    output wire        s_arready,
    output reg  [31:0] s_rdata,
    output reg  [1:0]  s_rresp,
    output reg         s_rvalid,
    input  wire        s_rready,

    output reg  [31:0] wr_addr,
    output reg  [31:0] wr_data,
    output reg  [3:0]  wr_strb,
    output wire        wr_commit,
    input  wire        wr_hit,
    output wire [31:0] rd_addr,
    output wire        rd_commit,
    input  wire [31:0] rd_data,
    input  wire        rd_hit
);
    reg have_aw, have_w;
    // Every register in this slave uses the same access permissions.

    assign s_awready = !have_aw && !s_bvalid;
    assign s_wready  = !have_w && !s_bvalid;
    assign s_arready = !s_rvalid;
    assign wr_commit = !rst && have_aw && have_w;
    assign rd_commit = !rst && s_arvalid && s_arready;
    assign rd_addr = s_araddr;

    always @(posedge clk) begin
        if (rst) begin
            have_aw <= 1'b0;
            have_w <= 1'b0;
            wr_addr <= 32'd0;
            wr_data <= 32'd0;
            wr_strb <= 4'd0;
            s_bresp <= 2'b00;
            s_bvalid <= 1'b0;
            s_rdata <= 32'd0;
            s_rresp <= 2'b00;
            s_rvalid <= 1'b0;
        end else begin
            if (s_awvalid && s_awready) begin
                wr_addr <= s_awaddr;
                have_aw <= 1'b1;
            end
            if (s_wvalid && s_wready) begin
                wr_data <= s_wdata;
                wr_strb <= s_wstrb;
                have_w <= 1'b1;
            end
            if (wr_commit) begin
                have_aw <= 1'b0;
                have_w <= 1'b0;
                s_bvalid <= 1'b1;
                s_bresp <= wr_hit ? 2'b00 : 2'b11;
            end else if (s_bready) begin
                s_bvalid <= 1'b0;
            end

            if (rd_commit) begin
                s_rdata <= rd_hit ? rd_data : 32'd0;
                s_rresp <= rd_hit ? 2'b00 : 2'b11;
                s_rvalid <= 1'b1;
            end else if (s_rready) begin
                s_rvalid <= 1'b0;
            end
        end
    end
endmodule

`default_nettype wire
