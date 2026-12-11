`timescale 1ns/1ps
// Run from rtl/: iverilog -g2012 -s irq_load_tb -o /tmp/irq_load_tb
//               ../tests/irq_load_tb.v *.v && vvp /tmp/irq_load_tb
module irq_load_tb;
    reg clk = 0, rst = 1, rx = 1;
    wire tx;
    wire [7:0] received;
    wire received_valid;
    integer acks = 0;
    localparam BIT_CYCLES = 16;

    always #20 clk = ~clk;
    lab11_core_v4 #(.INIT_FILE("../sw/v4_image.hex")) dut (
        .clk25(clk), .pixel_clk(clk), .pixel_rst(rst),
        .rst(rst), .ps2_clk(1'b1), .ps2_data(1'b1),
        .uart_txd_in(rx), .uart_rxd_out(tx)
    );
    defparam dut.u_rx.CLKS_PER_BIT = BIT_CYCLES;
    defparam dut.u_tx.CLKS_PER_BIT = BIT_CYCLES;
    uart_rx #(.CLKS_PER_BIT(BIT_CYCLES)) monitor (
        .clk(clk), .rst(rst), .rx_line(tx),
        .rx_data(received), .rx_valid(received_valid)
    );
    always @(posedge clk)
        if (!rst && received_valid && received == ".") acks = acks + 1;

    task key(input [7:0] value);
        begin
            @(negedge clk);
            force dut.k_ascii = value;
            force dut.k_special = 4'd0;
            force dut.k_valid = 1'b1;
            @(negedge clk);
            release dut.k_ascii;
            release dut.k_special;
            release dut.k_valid;
            repeat (1200) @(posedge clk);
        end
    endtask

    task uart_byte(input [7:0] value);
        integer bit_n;
        begin
            @(negedge clk); rx = 0;
            repeat (BIT_CYCLES) @(negedge clk);
            for (bit_n = 0; bit_n < 8; bit_n = bit_n + 1) begin
                rx = value[bit_n];
                repeat (BIT_CYCLES) @(negedge clk);
            end
            rx = ~^value; // 8O1 odd parity
            repeat (BIT_CYCLES) @(negedge clk);
            rx = 1;
            repeat (BIT_CYCLES + 200) @(negedge clk);
        end
    endtask

    initial begin
        repeat (5) @(posedge clk);
        @(negedge clk); rst = 0;
        repeat (15000) @(posedge clk);
        key("l"); key("o"); key("a"); key("d"); key(13);
        repeat (6000) @(posedge clk);
        // Short period is simulation-only; exercise the real fixed vector
        // while cmd_load waits for and processes a UART byte-write packet.
        @(negedge clk);
        dut.irq_period = 32'd1000;
        dut.irq_countdown = 32'd1000;
        dut.irq_periodic = 1'b1;
        dut.irq_enable = 1'b1;
        repeat (3000) @(posedge clk);
        if (dut.u_ram.mem[32'h1de8/4] == 0)
            $fatal(1, "IRQ vector did not increment irq_count");
        uart_byte(8'h01);
        uart_byte(8'h00); uart_byte(8'h20); uart_byte(8'h00); uart_byte(8'h00);
        uart_byte(8'h13);
        repeat (3000) @(posedge clk);
        if (acks == 0 || dut.u_ram.mem[32'h2000/4][7:0] !== 8'h13)
            $fatal(1, "UART load failed during IRQs: acks=%0d word=%h",
                   acks, dut.u_ram.mem[32'h2000/4]);
        if (dut.u_ram.mem[32'h1de8/4] < 2)
            $fatal(1, "IRQ stopped during UART load");
        $display("PASS: fixed-vector timer interrupts and Shell UART load coexist");
        $finish;
    end
    initial begin
        repeat (200000) @(posedge clk);
        $fatal(1, "IRQ/load test timeout");
    end
endmodule
