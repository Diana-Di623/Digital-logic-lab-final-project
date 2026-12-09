`timescale 1ns / 1ps
`default_nettype none
// SPI mode 0 byte engine for the Nexys A7 microSD slot.
// divider is the number of 25 MHz cycles minus one per SCK half-period.
module sd_spi (
    input wire clk,
    input wire rst,
    input wire start,
    input wire [7:0] tx_data,
    input wire [7:0] divider,
    input wire miso,
    output reg sck,
    output reg mosi,
    output reg [7:0] rx_data,
    output reg busy,
    output reg done
);
    reg [7:0] count;
    reg [2:0] bit_no;
    reg [7:0] tx_shift;
    reg [7:0] rx_shift;

    always @(posedge clk) begin
        if (rst) begin
            sck <= 1'b0;
            mosi <= 1'b1;
            rx_data <= 8'hff;
            busy <= 1'b0;
            done <= 1'b0;
            count <= 8'd0;
            bit_no <= 3'd0;
            tx_shift <= 8'hff;
            rx_shift <= 8'd0;
        end else if (start && !busy) begin
            busy <= 1'b1;
            done <= 1'b0;
            sck <= 1'b0;
            mosi <= tx_data[7];
            tx_shift <= tx_data;
            rx_shift <= 8'd0;
            bit_no <= 3'd0;
            count <= divider;
        end else if (busy) begin
            if (count != 8'd0) begin
                count <= count - 8'd1;
            end else begin
                count <= divider;
                sck <= ~sck;
                if (!sck) begin
                    // Rising edge: sample MISO (SPI mode 0).
                    rx_shift <= {rx_shift[6:0], miso};
                end else if (bit_no == 3'd7) begin
                    // Eighth falling edge: byte complete, SCK idles low.
                    rx_data <= rx_shift;
                    busy <= 1'b0;
                    done <= 1'b1;
                    mosi <= 1'b1;
                end else begin
                    bit_no <= bit_no + 3'd1;
                    tx_shift <= {tx_shift[6:0], 1'b1};
                    mosi <= tx_shift[6];
                end
            end
        end
    end
endmodule
`default_nettype wire
