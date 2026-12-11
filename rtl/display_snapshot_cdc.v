`timescale 1ns / 1ps
`default_nettype none
// Publish a coherent editor snapshot from 25 MHz to the 40 MHz pixel domain.
// The source bus is held until the destination acknowledges the toggle.
module display_snapshot_cdc (
    input  wire cpu_clk,
    input  wire cpu_rst,
    input  wire pixel_clk,
    input  wire pixel_rst,
    input  wire editor_busy,
    input  wire cursor_touch,
    input  wire [1169:0] line_start_in,
    input  wire [629:0] line_len_in,
    input  wire [1079:0] line_color_in,
    input  wire [6:0] view_in,
    input  wire [6:0] cursor_row_in,
    input  wire [6:0] cursor_col_in,
    output reg  [1169:0] line_start_out,
    output reg  [629:0] line_len_out,
    output reg  [1079:0] line_color_out,
    output reg  [6:0] view_out,
    output reg  [6:0] cursor_row_out,
    output reg  [6:0] cursor_col_out
);
    reg [1169:0] source_start;
    reg [629:0] source_len;
    reg [1079:0] source_color;
    reg [6:0] source_view, source_row, source_col;
    reg request_toggle, acknowledge_toggle;
    (* ASYNC_REG = "TRUE" *) reg [1:0] ack_sync;
    (* ASYNC_REG = "TRUE" *) reg [1:0] req_sync;
    reg pending;

    always @(posedge cpu_clk) begin
        if (cpu_rst) begin
            source_start <= 1170'd0;
            source_len <= 630'd0;
            source_color <= {90{12'hfff}};
            source_view <= 7'd0;
            source_row <= 7'd0;
            source_col <= 7'd0;
            request_toggle <= 1'b0;
            ack_sync <= 2'b00;
            pending <= 1'b1;
        end else begin
            ack_sync <= {ack_sync[0], acknowledge_toggle};
            if (editor_busy || cursor_touch) pending <= 1'b1;
            if (!editor_busy && !cursor_touch && pending &&
                ack_sync[1] == request_toggle) begin
                source_start <= line_start_in;
                source_len <= line_len_in;
                source_color <= line_color_in;
                source_view <= view_in;
                source_row <= cursor_row_in;
                source_col <= cursor_col_in;
                request_toggle <= ~request_toggle;
                pending <= 1'b0;
            end
        end
    end

    always @(posedge pixel_clk) begin
        if (pixel_rst) begin
            req_sync <= 2'b00;
            acknowledge_toggle <= 1'b0;
            line_start_out <= 1170'd0;
            line_len_out <= 630'd0;
            line_color_out <= {90{12'hfff}};
            view_out <= 7'd0;
            cursor_row_out <= 7'd0;
            cursor_col_out <= 7'd0;
        end else begin
            req_sync <= {req_sync[0], request_toggle};
            if (req_sync[1] != acknowledge_toggle) begin
                line_start_out <= source_start;
                line_len_out <= source_len;
                line_color_out <= source_color;
                view_out <= source_view;
                cursor_row_out <= source_row;
                cursor_col_out <= source_col;
                acknowledge_toggle <= req_sync[1];
            end
        end
    end
endmodule
`default_nettype wire
