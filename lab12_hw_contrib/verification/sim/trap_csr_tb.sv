`timescale 1ns/1ps
module trap_csr_tb;
    reg clk = 0, rst = 1;
    always #20 clk = ~clk;
    wire [15:0] led;
    lab11_core_v4 #(.INIT_FILE("sw/trap_csr_test.hex")) dut (
        .clk25(clk), .rst(rst), .ps2_clk(1'b1), .ps2_data(1'b1), .uart_txd_in(1'b1),
        .sw(16'd0), .led(led), .sd_cd_n(1'b1), .sd_miso(1'b1),
        .storage_done(1'b0), .storage_rdata(32'd0), .storage_resp(2'd0), .storage_status(2'd0)
    );
    initial begin
        repeat (5) @(negedge clk);
        rst = 0;
        wait (led === 16'h600D || led[15] === 1'b1);
        if (led !== 16'h600D) $fatal(1, "CSR or EBREAK test failed: %h", led);
        $display("PASS: six CSR encodings, zero-source no-write behavior, EBREAK, MEPC, MSTATUS and MRET");
        $finish;
    end
    initial begin
        #1000000;
        $fatal(1, "CSR or EBREAK test watchdog: pc=%h, led=%h", dut.iaddr, led);
    end
endmodule
