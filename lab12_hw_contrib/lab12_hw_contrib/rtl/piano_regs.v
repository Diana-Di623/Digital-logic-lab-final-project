`timescale 1ns / 1ps
`default_nettype none
module piano_regs (
    input wire clk, rst, write_en,
    input wire [11:0] write_offset, read_offset,
    input wire [31:0] write_data,
    input wire [3:0] write_mask,
    output reg [31:0] read_data,
    output reg [3:0] note,
    output reg note_valid,
    output reg [2:0] volume,
    output reg [31:0] hold_cycles
);
    integer i;
    always @(*) begin
        case (read_offset)
            12'h000: read_data = {28'd0, note};
            12'h004: read_data = {29'd0, volume};
            12'h008: read_data = hold_cycles;
            default: read_data = 0;
        endcase
    end
    always @(posedge clk) begin
        if (rst) begin
            note <= 0;
            note_valid <= 1;
            volume <= 2;
            hold_cycles <= 32'd6_250_000;
        end else begin
            note_valid <= 0;
            if (write_en) begin
                case (write_offset)
                    12'h000: if (write_mask[0]) begin
                        note <= write_data[3:0];
                        note_valid <= 1;
                    end
                    12'h004: if (write_mask[0])
                        volume <= write_data[2:0] > 4 ? 3'd4 : write_data[2:0];
                    12'h008: for (i = 0; i < 4; i = i + 1)
                        if (write_mask[i]) hold_cycles[8*i +: 8] <= write_data[8*i +: 8];
                    default: ;
                endcase
            end
        end
    end
endmodule
`default_nettype wire
