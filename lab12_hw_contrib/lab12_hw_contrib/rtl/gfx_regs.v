`timescale 1ns / 1ps
`default_nettype none
module gfx_regs (
    input wire clk, rst, write_en,
    input wire [11:0] write_offset, read_offset,
    input wire [31:0] write_data,
    input wire [3:0] write_mask,
    output reg [31:0] read_data,
    input wire [9:0] h_addr, v_addr,
    input wire active,
    output wire [11:0] pixel,
    output reg enabled, overlay
);
    reg [16:0] address;
    reg [11:0] color;
    wire [8:0] x = h_addr[9:1];
    wire [7:0] y = v_addr[8:1];
    wire [16:0] scan_address = ({9'd0, y} << 8) + ({9'd0, y} << 6) + {8'd0, x};
    wire pixel_write = write_en && write_offset == 12'h008 && write_mask[0] &&
                       write_data[0] && address < 17'd76800;

    framebuffer u_fb (
        .clk(clk), .we(pixel_write), .waddr(address), .wdata(color),
        .raddr(active ? scan_address : 17'd0), .rdata(pixel)
    );

    always @(*) begin
        case (read_offset)
            12'h000: read_data = {15'd0, address};
            12'h004: read_data = {20'd0, color};
            12'h010: read_data = {31'd0, enabled};
            12'h014: read_data = {31'd0, overlay};
            default: read_data = 0;
        endcase
    end

    always @(posedge clk) begin
        if (rst) begin
            address <= 0;
            color <= 0;
            enabled <= 0;
            overlay <= 0;
        end else if (write_en) begin
            case (write_offset)
                12'h000: begin
                    if (write_mask[0]) address[7:0] <= write_data[7:0];
                    if (write_mask[1]) address[15:8] <= write_data[15:8];
                    if (write_mask[2]) address[16] <= write_data[16];
                end
                12'h004: begin
                    if (write_mask[0]) color[7:0] <= write_data[7:0];
                    if (write_mask[1]) color[11:8] <= write_data[11:8];
                end
                12'h010: if (write_mask[0]) enabled <= write_data[0];
                12'h014: if (write_mask[0]) overlay <= write_data[0];
                default: ;
            endcase
        end
    end
endmodule
`default_nettype wire
