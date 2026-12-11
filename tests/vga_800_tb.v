`timescale 1ns/1ps
module vga_800_tb;
    reg clk = 0, rst = 1;
    always #12.5 clk = ~clk; // 40 MHz pixel clock
    wire [9:0] x, y;
    wire hs, vs, valid;
    integer active_pixels = 0, hsync_pixels = 0, vsync_pixels = 0;
    integer i;
    vga_ctrl dut (
        .pclk(clk), .reset(rst), .vga_data(12'd0),
        .h_addr(x), .v_addr(y), .hsync(hs), .vsync(vs),
        .valid(valid), .vga_r(), .vga_g(), .vga_b()
    );
    initial begin
        repeat (3) @(negedge clk);
        rst = 0;
        wait(dut.x_cnt == 1 && dut.y_cnt == 1);
        for (i = 0; i < 1056*628; i = i + 1) begin
            @(negedge clk);
            if (valid) begin
                active_pixels = active_pixels + 1;
                if (x >= 800 || y >= 600) $fatal(1, "active coordinate out of range");
            end
            if (hs) hsync_pixels = hsync_pixels + 1;
            if (vs) vsync_pixels = vsync_pixels + 1;
        end
        if (active_pixels != 800*600 ||
            hsync_pixels != 128*628 || vsync_pixels != 4*1056)
            $fatal(1, "timing mismatch active=%0d hs=%0d vs=%0d",
                   active_pixels, hsync_pixels, vsync_pixels);
        $display("PASS: 800x600@60 active area and sync timing");
        $finish;
    end
endmodule
