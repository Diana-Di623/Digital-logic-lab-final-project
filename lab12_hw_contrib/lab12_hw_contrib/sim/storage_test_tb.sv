`timescale 1ns/1ps
module storage_test_tb;
    reg clk = 0;
    always #5 clk = ~clk;
    reg miso = 0;
    wire cs_n, mosi;
    wire [15:0] led;
    wire [7:0] seg, an;
    lab11_top #(.INIT_FILE("sw/storage_test.hex")) uut(
        .CLK100MHZ(clk), .rst(1'b0), .ps2_clk(1'b1), .ps2_data(1'b1),
        .uart_txd_in(1'b1), .sw(16'd0), .led(led), .seven_seg(seg), .an(an),
        .qspi_miso(miso), .qspi_mosi(mosi), .qspi_csn(cs_n)
    );

    wire sck = uut.u_startup.USRCCLKO;
    reg [7:0] command;
    reg [23:0] address;
    reg [31:0] data_word;
    integer i;
    integer id_count = 0, data_count = 0;
    always @(negedge cs_n) begin
        if ($time > 100) begin
            for (i=7; i>=0; i=i-1) begin
                @(posedge sck);
                command[i] = mosi;
            end
            case (command)
                8'h9F: begin
                    data_word = 32'h20BA1800;
                    id_count++;
                    for (i=31; i>=8; i=i-1) begin
                        @(negedge sck);
                        miso <= data_word[i];
                    end
                end
                8'h03: begin
                    data_count++;
                    for (i=23; i>=0; i=i-1) begin
                        @(posedge sck);
                        address[i] = mosi;
                    end
                    if (address !== 24'd0) $fatal(1,"Wrong Flash address %h", address);
                    data_word = 32'hC0DE1234;
                    for (i=31; i>=0; i=i-1) begin
                        @(negedge sck);
                        miso <= data_word[i];
                    end
                end
                default: $fatal(1, "Wrong Flash command: %h", command);
            endcase
        end
    end

    integer checked_data = 0;
    always @(posedge uut.clk25) begin
        if (uut.storage_req && uut.storage_flash && uut.flash_done &&
            uut.storage_addr == 32'h30000000) begin
            if (uut.flash_rdata !== 32'h3412DEC0) $fatal(1, "Flash byte order wrong");
            checked_data++;
        end
        if (led === 16'hDEAD && uut.u_core.u_board_io.display_value[31:24] == 8'hBA)
            $fatal(1,"storage test stage failed: %h", uut.u_core.u_board_io.display_value);
    end

    initial begin
        wait (uut.u_core.u_board_io.display_value === 32'hD020BA18);
        #1;
        if (led !== 16'h600D || id_count != 2 || data_count != 2 || checked_data != 2)
            $fatal(1, "unexpected final LEDs, Flash request count or byte order check");
        if (uut.u_ddr.u_mig.writes != 6 || uut.u_ddr.u_mig.reads != 6)
            $fatal(1, "unexpected number of DDR operations");
        $display("PASS: CPU storage_test through AXI fabric, CDC, 64-bit AXI bridge, DDR model and serial Flash model");
        $finish;
    end
    initial begin
        #2000000;
        $fatal(1,"storage watchdog: pc=%h LED=%h display=%h",
            uut.u_core.u_cpu.pc, led, uut.u_core.u_board_io.display_value);
    end
endmodule
