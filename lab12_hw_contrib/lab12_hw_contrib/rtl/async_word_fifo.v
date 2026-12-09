`timescale 1ns / 1ps
`default_nettype none

module async_word_fifo #(
    parameter WIDTH = 64
) (
    input wire reset_wr, wr_clk, rd_clk,
    input wire push, pop,
    input wire [WIDTH-1:0] din,
    output wire [WIDTH-1:0] dout,
    output wire full, empty, wr_busy, rd_busy
);
    xpm_fifo_async #(
        .CDC_SYNC_STAGES(2), .DOUT_RESET_VALUE("0"), .ECC_MODE("no_ecc"),
        .FIFO_MEMORY_TYPE("distributed"), .FIFO_READ_LATENCY(0), .FIFO_WRITE_DEPTH(16),
        .FULL_RESET_VALUE(1), .PROG_EMPTY_THRESH(5), .PROG_FULL_THRESH(11),
        .RD_DATA_COUNT_WIDTH(1), .READ_DATA_WIDTH(WIDTH), .READ_MODE("fwft"),
        .RELATED_CLOCKS(0), .USE_ADV_FEATURES("0000"),
        .WRITE_DATA_WIDTH(WIDTH), .WR_DATA_COUNT_WIDTH(1)
    ) u_fifo (
        .rst(reset_wr), .wr_clk(wr_clk), .rd_clk(rd_clk),
        .wr_en(push), .rd_en(pop), .din(din), .dout(dout),
        .full(full), .empty(empty), .wr_rst_busy(wr_busy), .rd_rst_busy(rd_busy),
        .sleep(1'b0), .injectdbiterr(1'b0), .injectsbiterr(1'b0),
        .almost_empty(), .almost_full(), .data_valid(), .dbiterr(), .overflow(),
        .prog_empty(), .prog_full(), .rd_data_count(), .sbiterr(), .underflow(),
        .wr_ack(), .wr_data_count()
    );
endmodule
`default_nettype wire
