`timescale 1ns/1ps
module hw_test_tb;
    reg clk = 0, rst = 1;
    always #20 clk = ~clk;
    reg [15:0] sw = 16'h1234;
    wire [15:0] led;
    lab11_core_v4 #(.INIT_FILE("sw/hw_test.hex")) dut (
        .clk25(clk), .rst(rst), .ps2_clk(1'b1), .ps2_data(1'b1), .uart_txd_in(1'b1),
        .sw(sw), .led(led), .sd_cd_n(1'b1), .sd_miso(1'b1), .storage_done(1'b0),
        .storage_rdata(32'd0), .storage_resp(2'd0), .storage_status(2'd0)
    );
    initial begin
        repeat (5) @(negedge clk);
        rst = 0;
        wait (led === 16'hDEAD || dut.u_board_io.display_value === 32'h600D1234);
        if (led !== sw) $fatal(1, "RV32M failed, stage=%h", dut.u_board_io.display_value);
        sw = 16'hABCD;
        wait (dut.u_board_io.display_value === 32'h600DABCD);
        if (led !== sw) $fatal(1, "Switch update did not reach LEDs");
        $display("PASS: all RV32M operations, divide corner cases and board I/O");
        $finish;
    end
    initial begin
        #1000000;
        $fatal(1, "Hardware watchdog at %h", dut.iaddr);
    end
endmodule
