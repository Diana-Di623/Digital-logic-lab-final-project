`timescale 1ns / 1ps
`default_nettype none
module sd_spi_regs (
    input wire clk, rst, write_en,
    input wire [11:0] write_offset, read_offset,
    input wire [31:0] write_data,
    input wire [3:0] write_mask,
    output reg [31:0] read_data,
    output wire write_ready,
    input wire card_detect_n, miso,
    output reg reset_pin, cs_n, sck,
    output wire mosi
);
    localparam integer INIT_DIV = 32; // 390.625 kHz at 25 MHz
    reg [15:0] divider, ticks;
    reg [7:0] tx_shift, rx_shift;
    reg [2:0] bit_index;
    reg busy;
    (* ASYNC_REG = "TRUE" *) reg [1:0] cd_sync;
    assign write_ready = !busy;
    assign mosi = busy ? tx_shift[7] : 1'b1;

    always @(*) begin
        case (read_offset)
            12'h000: read_data = {30'd0, !cd_sync[1], busy};
            12'h004: read_data = {30'd0, reset_pin, cs_n};
            12'h008: read_data = {16'd0, divider};
            12'h00C: read_data = {24'd0, rx_shift};
            default: read_data = 0;
        endcase
    end
    always @(posedge clk) begin
        if (rst) begin
            cd_sync <= 2'b11;
            reset_pin <= 0;
            cs_n <= 1;
            sck <= 0;
            divider <= INIT_DIV;
            ticks <= 0;
            tx_shift <= 8'hFF;
            rx_shift <= 8'hFF;
            bit_index <= 0;
            busy <= 0;
        end else begin
            cd_sync <= {cd_sync[0], card_detect_n};
            if (busy) begin
                if (ticks != 0) ticks <= ticks - 1'b1;
                else begin
                    ticks <= divider - 1'b1;
                    sck <= !sck;
                    if (!sck) rx_shift <= {rx_shift[6:0], miso};
                    else if (bit_index == 0) busy <= 0;
                    else begin
                        bit_index <= bit_index - 1'b1;
                        tx_shift <= {tx_shift[6:0], 1'b1};
                    end
                end
            end else if (write_en) begin
                case (write_offset)
                    12'h004: if (write_mask[0]) begin
                        cs_n <= write_data[0];
                        reset_pin <= write_data[1];
                    end
                    12'h008: if (&write_mask[1:0])
                        divider <= write_data[15:0] < 2 ? 16'd2 : write_data[15:0];
                    12'h00C: if (write_mask[0]) begin
                        tx_shift <= write_data[7:0];
                        bit_index <= 7;
                        ticks <= divider - 1'b1;
                        busy <= 1;
                    end
                    default: ;
                endcase
            end
        end
    end
endmodule
`default_nettype wire
