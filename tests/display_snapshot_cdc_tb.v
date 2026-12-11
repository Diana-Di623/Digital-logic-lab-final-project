`timescale 1ns/1ps
module display_snapshot_cdc_tb;
    reg cpu_clk = 0, pixel_clk = 0;
    always #20 cpu_clk = ~cpu_clk;
    always #12.5 pixel_clk = ~pixel_clk;
    reg cpu_rst = 1, pixel_rst = 1;
    reg editor_busy = 0, cursor_touch = 0;
    reg [1169:0] line_start_in = 0;
    reg [629:0] line_len_in = 0;
    reg [1079:0] line_color_in = {90{12'hfff}};
    reg [6:0] view_in = 0, cursor_row_in = 0, cursor_col_in = 0;
    wire [1169:0] line_start_out;
    wire [629:0] line_len_out;
    wire [1079:0] line_color_out;
    wire [6:0] view_out, cursor_row_out, cursor_col_out;
    display_snapshot_cdc dut (
        .cpu_clk(cpu_clk), .cpu_rst(cpu_rst),
        .pixel_clk(pixel_clk), .pixel_rst(pixel_rst),
        .editor_busy(editor_busy), .cursor_touch(cursor_touch),
        .line_start_in(line_start_in), .line_len_in(line_len_in),
        .line_color_in(line_color_in), .view_in(view_in),
        .cursor_row_in(cursor_row_in), .cursor_col_in(cursor_col_in),
        .line_start_out(line_start_out), .line_len_out(line_len_out),
        .line_color_out(line_color_out), .view_out(view_out),
        .cursor_row_out(cursor_row_out), .cursor_col_out(cursor_col_out)
    );
    initial begin
        repeat (3) @(negedge cpu_clk);
        cpu_rst = 0; pixel_rst = 0;
        repeat (12) @(negedge pixel_clk);
        if (line_len_out[6:0] !== 0) $fatal(1, "initial snapshot");
        @(negedge cpu_clk); editor_busy = 1;
        line_start_in[12:0] = 13'd27;
        line_len_in[6:0] = 7'd80;
        view_in = 7'd9;
        cursor_row_in = 7'd12;
        cursor_col_in = 7'd78;
        repeat (6) @(negedge pixel_clk);
        if (line_len_out[6:0] !== 0) $fatal(1, "partial rebuild leaked");
        @(negedge cpu_clk); editor_busy = 0;
        repeat (14) @(negedge pixel_clk);
        if (line_start_out[12:0] !== 13'd27 ||
            line_len_out[6:0] !== 7'd80 ||
            view_out !== 7'd9 || cursor_row_out !== 7'd12 ||
            cursor_col_out !== 7'd78)
            $fatal(1, "coherent snapshot not transferred");
        $display("PASS: display snapshot crosses 25/40 MHz coherently");
        $finish;
    end
    initial begin
        #20000;
        $fatal(1, "CDC timeout");
    end
endmodule
