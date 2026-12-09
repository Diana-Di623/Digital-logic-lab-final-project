`timescale 1ns/1ps
module expansion_tb;
    parameter CARD_PRESENT = 1;
    reg clk = 0, rst = 1, miso = 1;
    always #20 clk = ~clk;
    wire sck, cs_n, mosi;
    wire [15:0] led;
    lab11_core_v4 #(.INIT_FILE("sw/expansion_test.hex")) dut (
        .clk25(clk), .rst(rst), .ps2_clk(1'b1), .ps2_data(1'b1), .uart_txd_in(1'b1),
        .sw(16'd0), .led(led), .sd_cd_n(!CARD_PRESENT), .sd_miso(miso), .sd_sck(sck),
        .sd_cs_n(cs_n), .sd_mosi(mosi), .storage_done(1'b0), .storage_rdata(32'd0),
        .storage_resp(2'd0), .storage_status(2'd0)
    );

    integer idle_edges = 0, irq_acks = 0, pixels = 0, note_starts = 0;
    reg saw_env = 0, saw_irq = 0, sd_cmd0 = 0;
    always @(posedge sck) if (cs_n) idle_edges = idle_edges + 1;
    always @(posedge clk) if (!rst) begin
        if (dut.u_cpu.u_trap.take_exception) saw_env <= 1;
        if (dut.u_cpu.u_trap.take_irq) saw_irq <= 1;
        if (dut.dev_wc[dut.TIMER_DEV] && dut.dev_wa[32*dut.TIMER_DEV +: 12] == 12'h010)
            irq_acks <= irq_acks + 1;
        if (dut.u_gfx.pixel_write) pixels <= pixels + 1;
        if (dut.audio_note_valid && dut.audio_note_data[3]) note_starts <= note_starts + 1;
    end

    integer i;
    reg [47:0] cmd;
    always @(negedge cs_n) if (!rst) begin
        if (idle_edges < 80) $fatal(1, "SD requires 80 startup clocks with CS high");
        for (i = 47; i >= 0; i = i - 1) begin
            @(posedge sck);
            cmd[i] = mosi;
        end
        if (cmd !== 48'h400000000095) $fatal(1, "Bad CMD0: %h", cmd);
        // Provide the R1 idle response during the first response byte.
        @(negedge sck);
        miso <= 0;
        repeat (7) @(negedge sck);
        miso <= 1;
        sd_cmd0 = 1;
    end

    localparam [31:0] EXPECTED = CARD_PRESENT ? 32'he000600d : 32'he001600d;
    initial begin
        repeat (5) @(negedge clk);
        rst = 0;
        wait (led === 16'hdead || dut.u_board_io.display_value === EXPECTED);
        if (led !== 16'h600d || !saw_env || !saw_irq || irq_acks != 1 ||
            pixels != 320 || note_starts != 1 || sd_cmd0 != CARD_PRESENT ||
            dut.u_gfx.u_fb.mem[0] !== 12'hf00 || dut.u_gfx.u_fb.mem[319] !== 12'hf00)
            $fatal(1, "Expansion failed: display=%h stage=%d pc=%h", dut.u_board_io.display_value,
                   dut.u_cpu.myregfile.regs[23], dut.iaddr);
        $display("PASS: PACK16, ECALL/CSR/MRET, one-shot IRQ, audio, graphics, microSD presence=%0d", CARD_PRESENT);
        $finish;
    end
    initial begin
        #100000000;
        $fatal(1, "Expansion watchdog: display=%h pc=%h", dut.u_board_io.display_value, dut.iaddr);
    end
endmodule
