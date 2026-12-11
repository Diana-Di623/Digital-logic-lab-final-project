`timescale 1ns/1ps
// Run from rtl/:
// iverilog -g2012 -s piano_load_tb -o /tmp/piano_load_tb ../tests/piano_load_tb.v *.v
// vvp /tmp/piano_load_tb
// UART uses real serial frames at a faster simulation-only baud rate.
// Keyboard events enter at the decoded PS/2 boundary, before the hardware FIFO.
module piano_load_tb;
    reg clk = 0, rst = 1, rx = 1;
    wire tx;
    wire [3:0] note;
    wire valid;
    wire [2:0] volume;
    wire [31:0] hold_cycles;
    localparam BIT_CYCLES = 16;
    reg [31:0] app_image [0:16383];
    integer words = 0, i, j, before_ack, prompts = 0, before_prompt;
    integer acks = 0, regs = 0, starts = 0, triggers = 0;
    reg [255:0] display_tail = 0;
    reg saw_42 = 0;
    wire [7:0] received;
    wire received_valid;

    lab11_core_v4 #(.INIT_FILE("../sw/v4_image.hex")) dut (
        .clk25(clk), .pixel_clk(clk), .pixel_rst(rst),
        .rst(rst), .ps2_clk(1'b1), .ps2_data(1'b1),
        .uart_txd_in(rx), .uart_rxd_out(tx),
        .audio_note_data(note), .audio_note_valid(valid),
        .audio_volume(volume), .audio_hold_cycles(hold_cycles)
    );
    defparam dut.u_rx.CLKS_PER_BIT = BIT_CYCLES;
    defparam dut.u_tx.CLKS_PER_BIT = BIT_CYCLES;
    uart_rx #(.CLKS_PER_BIT(BIT_CYCLES)) monitor (
        .clk(clk), .rst(rst), .rx_line(tx),
        .rx_data(received), .rx_valid(received_valid)
    );
    always #20 clk = ~clk;
    always @(posedge clk) begin
        if (!rst && received_valid) begin
            if (received == ".") acks = acks + 1;
            if (received == "R") regs = regs + 1;
            if (received == "G") starts = starts + 1;
        end
        if (!rst && valid && note[3]) triggers = triggers + 1;
        if (!rst && dut.disp_store) begin
            display_tail = {display_tail[247:0], dut.din[7:0]};
            if (dut.din[7:0] == ">") prompts = prompts + 1;
            if (display_tail[23:0] == 24'h34320d) saw_42 = 1;
        end
    end

    task uart_byte(input [7:0] value);
        integer bit_n;
        begin
            @(negedge clk); rx = 0;
            repeat (BIT_CYCLES) @(negedge clk);
            for (bit_n = 0; bit_n < 8; bit_n = bit_n + 1) begin
                rx = value[bit_n];
                repeat (BIT_CYCLES) @(negedge clk);
            end
            rx = ~^value;
            repeat (BIT_CYCLES) @(negedge clk);
            rx = 1;
            repeat (BIT_CYCLES + 200) @(negedge clk);
        end
    endtask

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

    task piano_command;
        begin key("p"); key("i"); key("a"); key("n"); key("o"); key(13); end
    endtask

    task expect_note(input [7:0] letter, input [3:0] expected);
        integer old_triggers;
        begin
            old_triggers = triggers;
            key(letter);
            if (note !== expected || triggers != old_triggers + 1)
                $fatal(1, "key %c: note %x, expected %x, triggers %0d", letter, note, expected, triggers);
        end
    endtask

    initial begin
        // The app is read only by this test's host sender, never preloaded into DUT RAM.
        $readmemh("../sw/piano.hex", app_image);
        for (i = 2048; i < 14336; i = i + 1)
            if (^app_image[i] !== 1'bx) words = words + 1;
        if (words == 0) $fatal(1, "missing app image");
        repeat (5) @(posedge clk);
        @(negedge clk); rst = 0;
        repeat (15000) @(posedge clk);
        piano_command;
        repeat (6000) @(posedge clk);
        if (display_tail[191:0] !== {"Unknown Command: piano", 8'h0d, 8'h3e})
            $fatal(1, "piano must not be built into Shell: %s", display_tail);
        if (triggers != 0) $fatal(1, "Shell triggered audio");
        key("l"); key("o"); key("a"); key("d"); key(13);
        repeat (6000) @(posedge clk);
        // Register through the same generic protocol as uart_load.py --register piano.
        before_ack = regs;
        uart_byte(8'h10);
        uart_byte("p"); uart_byte("i"); uart_byte("a"); uart_byte("n"); uart_byte("o");
        repeat (7) uart_byte(0);
        uart_byte(0); uart_byte(8'h20); uart_byte(0); uart_byte(0);
        for (j = 0; j < 4; j = j + 1) uart_byte((words * 4) >> (8*j));
        wait (regs == before_ack + 1);
        for (i = 0; i < words * 4; i = i + 1) begin
            before_ack = acks;
            uart_byte(1);
            for (j = 0; j < 4; j = j + 1) uart_byte((8192 + i) >> (8*j));
            uart_byte(app_image[2048 + i/4] >> (8*(i%4)));
            wait (acks == before_ack + 1);
        end
        for (i = 0; i < words; i = i + 1)
            if (dut.u_ram.mem[2048+i] !== app_image[2048+i])
                $fatal(1, "UART download mismatch at word %0d", i);
        uart_byte(2);
        repeat (15000) @(posedge clk);
        if (starts < 1 || hold_cycles != 6250000 || volume != 2)
            $fatal(1, "app did not start: G=%0d hold=%0d volume=%0d display=%s", starts, hold_cycles, volume, display_tail);
        expect_note("a", 8); expect_note("S", 9); expect_note("d", 10);
        expect_note("f", 11); expect_note("g", 12); expect_note("h", 13);
        expect_note("j", 14); expect_note("k", 15); expect_note("k", 15);
        before_ack = triggers;
        key("z");
        if (triggers != before_ack) $fatal(1, "unmapped key played a note");
        repeat (5) key("-");
        if (volume != 0) $fatal(1, "minimum volume clamp");
        repeat (6) key("+");
        if (volume != 4) $fatal(1, "maximum volume clamp");
        before_prompt = prompts;
        key(27);
        repeat (6000) @(posedge clk);
        if (note != 0 || prompts != before_prompt + 1)
            $fatal(1, "Esc did not stop audio and return to Shell");
        // Restart using the generic application table, then return a second time.
        piano_command;
        repeat (6000) @(posedge clk);
        if (volume != 2) $fatal(1, "registered app did not restart");
        expect_note("a", 8);
        before_prompt = prompts;
        key(27);
        repeat (6000) @(posedge clk);
        if (prompts != before_prompt + 1) $fatal(1, "second return failed");
        key("("); key("9"); key("+"); key("6"); key("*"); key("6"); key(")"); key("-"); key("3"); key(13);
        repeat (10000) @(posedge clk);
        if (!saw_42) $fatal(1, "Shell math failed after app return");
        $display("PASS: UART downloaded %0d bytes with per-byte ACK; PS/2 app mapping, volume, Esc, registered restart and Shell math", words*4);
        $finish;
    end
    initial begin
        repeat (3000000) @(posedge clk);
        $fatal(1, "timeout: acks=%0d prompts=%0d display=%s", acks, prompts, display_tail);
    end
endmodule
