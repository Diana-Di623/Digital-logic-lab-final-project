`timescale 1ns / 1ps
`default_nettype none

// Read-only SPI mode 0. The address window supplies four consecutive bytes.
module spi_flash_reader #(
    parameter HALF_PERIOD = 4
) (
    input wire clk, rst, ready, req, read_id,
    input wire [23:0] addr,
    output wire done,
    output reg [31:0] rdata,
    output reg cs_n, sck,
    output wire mosi,
    input wire miso
);
    localparam IDLE = 2'd0, SHIFT = 2'd1, DONE = 2'd2;
    reg [1:0] state;
    reg [31:0] tx_shift, rx_shift;
    reg [5:0] tx_bits, rx_bits;
    reg id_transfer;
    localparam DIV_WIDTH = (HALF_PERIOD <= 1) ? 1 : $clog2(HALF_PERIOD);
    reg [DIV_WIDTH-1:0] divider;
    (* ASYNC_REG = "TRUE" *) reg [1:0] miso_sync;

    // Allow two system clocks for the return data before the next SPI edge.
    always @(posedge clk) miso_sync <= {miso_sync[0], miso};

    assign done = (state == DONE);
    assign mosi = tx_shift[31];

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            cs_n <= 1;
            sck <= 0;
            divider <= 0;
            tx_shift <= 0;
            rx_shift <= 0;
            tx_bits <= 0;
            rx_bits <= 0;
            id_transfer <= 0;
            rdata <= 0;
        end else begin
            case (state)
                IDLE: if (req && ready) begin
                    cs_n <= 0;
                    sck <= 0;
                    divider <= 0;
                    tx_shift <= read_id ? 32'h9F00_0000 : {8'h03, addr};
                    rx_shift <= 0;
                    tx_bits <= read_id ? 6'd8 : 6'd32;
                    rx_bits <= read_id ? 6'd24 : 6'd32;
                    id_transfer <= read_id;
                    state <= SHIFT;
                end
                SHIFT: begin
                    if (divider == HALF_PERIOD - 1) begin
                        divider <= 0;
                        if (!sck) begin
                            sck <= 1;
                            if (tx_bits == 0) begin
                                rx_shift <= {rx_shift[30:0], miso_sync[1]};
                                rx_bits <= rx_bits - 1'b1;
                            end
                        end else begin
                            sck <= 0;
                            if (tx_bits != 0) begin
                                tx_bits <= tx_bits - 1'b1;
                                tx_shift <= tx_shift << 1;
                            end else if (rx_bits == 0) begin
                                state <= DONE;
                                rdata <= id_transfer ? {8'd0, rx_shift[23:0]} :
                                    {rx_shift[7:0], rx_shift[15:8], rx_shift[23:16], rx_shift[31:24]};
                            end
                        end
                    end else divider <= divider + 1'b1;
                end
                DONE: begin
                    // Keep CS low for one system clock after the last falling edge.
                    cs_n <= 1;
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
`default_nettype wire
