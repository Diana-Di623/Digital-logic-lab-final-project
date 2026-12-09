`timescale 1ns/1ps
module shell_tb;
    reg clk = 0, rst = 1, ps2_clk = 1, ps2_data = 1;
    wire [3:0] r,g,b;
    wire hs,vs;
    string printed = "";
    integer frames = 0;
    always #20 clk = ~clk;

    lab11_core_v4 uut(
        .clk25(clk), .rst(rst), .ps2_clk(ps2_clk), .ps2_data(ps2_data),
        .uart_txd_in(1'b1), .vga_hs(hs), .vga_vs(vs), .vga_r(r), .vga_g(g), .vga_b(b),
        .sw(16'h0000), .sd_cd_n(1'b1), .sd_miso(1'b1),
        .storage_done(1'b0), .storage_rdata(32'd0), .storage_resp(2'd0), .storage_status(2'd0)
    );

    always @(posedge clk) begin
        if (!rst && uut.app_wr) printed = {printed,$sformatf("%c", uut.display_write_data[7:0])};
        if (!rst && uut.scan_valid) frames++;
    end

    task ps2_bit(input reg v);
        ps2_data = v;
        repeat (8) @(negedge clk);
        ps2_clk = 0;
        repeat (8) @(negedge clk);
        ps2_clk = 1;
    endtask

    task frame(input reg [7:0] code);
        integer b;
        begin
            ps2_bit(0);
            for (b=0; b<8; b=b+1) ps2_bit(code[b]);
            ps2_bit(~^code);
            ps2_bit(1);
            repeat (24) @(negedge clk);
        end
    endtask

    task key(input reg [7:0] code);
        frame(code); frame(8'hF0); frame(code);
    endtask

    task expect_text(input string needle);
        integer i, count;
        begin
            repeat (5000) @(negedge clk);
            count = 0;
            for (i=0; i<=printed.len()-needle.len(); i=i+1)
                if (printed.substr(i,i+needle.len()-1) == needle) count++;
            if (!count) begin
                $display("actual text: [%s]", printed);
                $fatal(1, "expected %s", needle);
            end
        end
    endtask

    initial begin
        repeat (10) @(negedge clk);
        rst = 0;
        expect_text("RISC-V shell (v4)");
        key(8'h33); key(8'h24); key(8'h4b); key(8'h4b);
        key(8'h4d); key(8'h66); key(8'h44); key(8'h5a);
        expect_text("Hello World!");
        key(8'h2c); key(8'h43); key(8'h3a); key(8'h24); key(8'h5a);
        expect_text("Time: 0 s");
        key(8'h2b); key(8'h43); key(8'h32); key(8'h29); key(8'h16); key(8'h45); key(8'h5a);
        expect_text("fib(10) = 55");
        key(8'h22); key(8'h5a);
        expect_text("Unknown Command: x");
        repeat (35) begin
            key(8'h22); key(8'h5a);
            repeat (2000) @(negedge clk);
        end
        wait (uut.view_offset > 0);
        @(negedge clk);
        $display("frames %0d scroll %0d row %0d rb_row %0d end_idx %0d state %0d printed %0d", frames, uut.view_offset, uut.cursor_row, uut.u_ed.rb_row, uut.u_ed.end_idx, uut.u_ed.state, printed.len());
        if (frames < 57 || uut.view_offset == 0)
            $fatal(1,"expected valid PS/2 frames and VGA scrolling, got frames %0d scroll %0d",
                frames, uut.view_offset);
        if (^{hs,vs,r,g,b} === 1'bx) $fatal(1, "unknown VGA signal");
        $display("PASS: original shell, physical PS/2 frames, edited hello, time, fib 10, unknown command and scroll");
        $finish;
    end
    initial begin
        #80000000;
        $fatal(1, "shell watchdog");
    end
endmodule
