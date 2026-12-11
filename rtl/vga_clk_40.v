`timescale 1ns / 1ps
`default_nettype none
// 100 MHz board clock -> 40 MHz VESA 800x600 pixel clock.
// MMCM VCO = 100 * 8 = 800 MHz; CLKOUT0 = 800 / 20 = 40 MHz.
module vga_clk_40 (
    input  wire clk100,
    output wire clk40,
    output wire locked
);
    wire feedback_raw, feedback;
    wire pixel_raw;
    MMCME2_BASE #(
        .BANDWIDTH("OPTIMIZED"),
        .CLKIN1_PERIOD(10.0),
        .DIVCLK_DIVIDE(1),
        .CLKFBOUT_MULT_F(8.0),
        .CLKOUT0_DIVIDE_F(20.0),
        .CLKOUT0_DUTY_CYCLE(0.5),
        .CLKOUT0_PHASE(0.0),
        .STARTUP_WAIT("FALSE")
    ) u_mmcm (
        .CLKIN1(clk100), .CLKFBIN(feedback), .CLKFBOUT(feedback_raw),
        .CLKOUT0(pixel_raw), .LOCKED(locked),
        .PWRDWN(1'b0), .RST(1'b0)
    );
    BUFG u_feedback_buf (.I(feedback_raw), .O(feedback));
    BUFG u_pixel_buf (.I(pixel_raw), .O(clk40));
endmodule
`default_nettype wire
