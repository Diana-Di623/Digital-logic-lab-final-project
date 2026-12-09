`timescale 1ns / 1ps
`default_nettype none

// One outstanding CPU memory operation. Keep the result until MEM advances.
module axi_lite_master (
    input  wire        clk,
    input  wire        rst,
    input  wire        req,
    input  wire        req_write,
    input  wire [31:0] req_addr,
    input  wire [31:0] req_data,
    input  wire [3:0]  req_strb,
    input  wire        retire,
    output wire        done,
    output reg  [31:0] read_data,
    output reg  [1:0]  response,

    output wire [31:0] m_awaddr,
    output wire [2:0]  m_awprot,
    output wire        m_awvalid,
    input  wire        m_awready,
    output reg  [31:0] m_wdata,
    output reg  [3:0]  m_wstrb,
    output wire        m_wvalid,
    input  wire        m_wready,
    input  wire [1:0]  m_bresp,
    input  wire        m_bvalid,
    output wire        m_bready,
    output wire [31:0] m_araddr,
    output wire [2:0]  m_arprot,
    output wire        m_arvalid,
    input  wire        m_arready,
    input  wire [31:0] m_rdata,
    input  wire [1:0]  m_rresp,
    input  wire        m_rvalid,
    output wire        m_rready
);
    localparam IDLE = 3'd0, WRITE = 3'd1, WRITE_RESP = 3'd2,
               READ = 3'd3, READ_RESP = 3'd4, DONE = 3'd5;
    reg [2:0] state;
    reg [31:0] addr;
    reg aw_pending, w_pending;

    assign done = (state == DONE);
    assign m_awaddr = addr;
    assign m_araddr = addr;
    assign m_awprot = 3'b000;
    assign m_arprot = 3'b000;
    assign m_awvalid = (state == WRITE) && aw_pending;
    assign m_wvalid  = (state == WRITE) && w_pending;
    assign m_bready  = (state == WRITE_RESP);
    assign m_arvalid = (state == READ);
    assign m_rready  = (state == READ_RESP);

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            addr <= 32'd0;
            aw_pending <= 1'b0;
            w_pending <= 1'b0;
            m_wdata <= 32'd0;
            m_wstrb <= 4'd0;
            read_data <= 32'd0;
            response <= 2'b00;
        end else begin
            case (state)
                IDLE: if (req) begin
                    addr <= req_addr;
                    if (req_write) begin
                        m_wdata <= req_data;
                        m_wstrb <= req_strb;
                        aw_pending <= 1'b1;
                        w_pending <= 1'b1;
                        state <= WRITE;
                    end else begin
                        state <= READ;
                    end
                end
                WRITE: begin
                    if (m_awready) aw_pending <= 1'b0;
                    if (m_wready) w_pending <= 1'b0;
                    if ((!aw_pending || m_awready) && (!w_pending || m_wready))
                        state <= WRITE_RESP;
                end
                WRITE_RESP: if (m_bvalid) begin
                    response <= m_bresp;
                    state <= DONE;
                end
                READ: if (m_arready) state <= READ_RESP;
                READ_RESP: if (m_rvalid) begin
                    read_data <= (m_rresp == 2'b00) ? m_rdata : 32'd0;
                    response <= m_rresp;
                    state <= DONE;
                end
                DONE: if (retire) state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end
endmodule

`default_nettype wire
