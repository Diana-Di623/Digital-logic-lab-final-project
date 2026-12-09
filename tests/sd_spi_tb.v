`timescale 1ns/1ps
module sd_spi_tb;
    reg clk = 0;
    always #20 clk = ~clk; // 25 MHz
    reg rst = 1;
    reg start = 0;
    reg [7:0] tx_data = 0;
    reg [7:0] divider = 0;
    reg miso = 1;
    wire sck, mosi, busy, done;
    wire [7:0] rx_data;
    reg [7:0] sent;
    integer bit_count;
    sd_spi dut (
        .clk(clk), .rst(rst), .start(start), .tx_data(tx_data),
        .divider(divider), .miso(miso), .sck(sck), .mosi(mosi),
        .rx_data(rx_data), .busy(busy), .done(done)
    );

    always @(posedge sck) begin
        sent = {sent[6:0], mosi};
        bit_count = bit_count + 1;
        // Mode-0 MISO for next falling/rising pair is driven below.
    end

    initial begin
        sent = 0;
        bit_count = 0;
        repeat (3) @(negedge clk);
        rst = 0;
        tx_data = 8'ha5;
        divider = 2;
        miso = 1;
        start = 1;
        @(negedge clk);
        start = 0;
        wait(done);
        if (bit_count != 8 || sent != 8'ha5 || rx_data != 8'hff || busy || sck)
            $fatal(1, "SPI mismatch sent=%h bits=%0d rx=%h busy=%b sck=%b",
                   sent, bit_count, rx_data, busy, sck);
        $display("sd_spi_tb PASS");
        $finish;
    end
    initial begin
        #100000;
        $fatal(1, "SPI timeout");
    end
endmodule
