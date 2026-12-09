`timescale 1ns / 1ps
`default_nettype none

module board_io(
    input  wire        clk,
    input  wire        rst,
    input  wire [31:0] wdata,
    input  wire [1:0]  led_we,
    input  wire [3:0]  seg_we,
    output wire [15:0] sw_value,
    input  wire [15:0] sw,
    output reg  [15:0] led,
    output wire [7:0]  seg,
    output wire [7:0]  an
);
    (* ASYNC_REG = "TRUE" *) reg [15:0] sw_meta, sw_sync;
    reg [31:0] display_value;
    reg        display_en;
    reg [17:0] scan_count;
    wire [2:0] digit = scan_count[17:15];
    wire [3:0] nibble = display_value[{digit, 2'b00} +: 4];
    reg  [6:0] pattern;
    integer i;

    assign sw_value = sw_sync;
    // AN[0] is the rightmost digit. Low level enables a digit or segment.
    assign an = display_en ? ~(8'b0000_0001 << digit) : 8'hFF;
    assign seg = {1'b1, pattern};

    always @(posedge clk) begin
        if (rst) begin
            sw_meta <= 16'd0;
            sw_sync <= 16'd0;
            led <= 16'd0;
            display_value <= 32'd0;
            display_en <= 1'b0;
            scan_count <= 18'd0;
        end else begin
            sw_meta <= sw;
            sw_sync <= sw_meta;
            scan_count <= scan_count + 18'd1;
            for (i = 0; i < 2; i = i + 1) begin
                if (led_we[i]) led[i*8 +: 8] <= wdata[i*8 +: 8];
            end
            for (i = 0; i < 4; i = i + 1) begin
                if (seg_we[i]) display_value[i*8 +: 8] <= wdata[i*8 +: 8];
            end
            if (|seg_we) display_en <= 1'b1;
        end
    end

    always @(*) begin
        case (nibble)  // {g,f,e,d,c,b,a}, active low
            4'h0: pattern = 7'b1000000;
            4'h1: pattern = 7'b1111001;
            4'h2: pattern = 7'b0100100;
            4'h3: pattern = 7'b0110000;
            4'h4: pattern = 7'b0011001;
            4'h5: pattern = 7'b0010010;
            4'h6: pattern = 7'b0000010;
            4'h7: pattern = 7'b1111000;
            4'h8: pattern = 7'b0000000;
            4'h9: pattern = 7'b0010000;
            4'hA: pattern = 7'b0001000;
            4'hB: pattern = 7'b0000011;
            4'hC: pattern = 7'b1000110;
            4'hD: pattern = 7'b0100001;
            4'hE: pattern = 7'b0000110;
            4'hF: pattern = 7'b0001110;
            default: pattern = 7'b1111111;
        endcase
    end
endmodule

`default_nettype wire
