`timescale 1ns / 1ps
`default_nettype none
module timer_regs (
    input wire clk, rst, irq_reset,
    input wire write_en,
    input wire [11:0] write_offset, read_offset,
    input wire [31:0] write_data,
    input wire [3:0] write_mask,
    output reg [31:0] read_data,
    output wire irq
);
    reg [31:0] cycles, seconds, period, countdown;
    reg [24:0] second_div;
    reg enabled, periodic, pending;
    wire [31:0] mask = {{8{write_mask[3]}}, {8{write_mask[2]}},
                        {8{write_mask[1]}}, {8{write_mask[0]}}};
    wire [31:0] next_period = (period & ~mask) | (write_data & mask);
    assign irq = pending;

    always @(*) begin
        case (read_offset)
            12'h004: read_data = seconds;
            12'h008: read_data = period;
            12'h00C: read_data = {30'd0, periodic, enabled};
            12'h010: read_data = {31'd0, pending};
            default: read_data = cycles;
        endcase
    end

    always @(posedge clk) begin
        if (rst) begin
            cycles <= 0;
            second_div <= 0;
            seconds <= 0;
        end else begin
            cycles <= cycles + 1'b1;
            if (second_div == 25'd24_999_999) begin
                second_div <= 0;
                seconds <= seconds + 1'b1;
            end else second_div <= second_div + 1'b1;
        end
    end

    always @(posedge clk) begin
        if (irq_reset) begin
            period <= 32'd25_000_000;
            countdown <= 32'd25_000_000;
            enabled <= 0;
            periodic <= 0;
            pending <= 0;
        end else begin
            if (write_en && write_offset == 12'h008) begin
                period <= next_period;
                if (!enabled) countdown <= next_period;
            end
            if (write_en && write_mask[0] && write_offset == 12'h00C) begin
                enabled <= write_data[0];
                periodic <= write_data[1];
                countdown <= period;
                if (!write_data[0]) pending <= 0;
            end else if (enabled) begin
                if (countdown <= 1) begin
                    pending <= 1;
                    if (periodic) countdown <= period;
                    else enabled <= 0;
                end else countdown <= countdown - 1'b1;
            end
            if (write_en && write_mask[0] && write_offset == 12'h010 && write_data[0])
                pending <= 0;
        end
    end
endmodule
`default_nettype wire
