`timescale 1ns / 1ps
`default_nettype none
//==========================================================================
// vga_ctrl.v —— 800x600@60 VGA 时序控制器（40 MHz 像素时钟）
//
// 来源：win 端 lab00 工程原文件（lab07_on_board 上板验证过），按原文复制，
//       只加了这一行注释头。https://11.2.1 要求把扫描坐标换算成字符阵列坐标，
//       本模块只负责时序，坐标换算放在 char_display.v。
//
// pclk = 40MHz；h_addr/v_addr 只在 valid 有效期为真实像素坐标 0..799 / 0..599。
// reset 为**高有效异步复位**；外层统一接 rst。
//==========================================================================
module vga_ctrl(
    input wire  pclk,
    input wire  reset,
    input wire [11:0] vga_data,
    output wire [9:0] h_addr,
    output wire [9:0] v_addr,
    output wire  hsync,
    output wire  vsync,
    output wire  valid,
    output wire [3:0] vga_r,
    output wire [3:0] vga_g,
    output wire [3:0] vga_b
);

// VESA 800x600@60: H 128 sync + 88 back + 800 active + 40 front;
// V 4 sync + 23 back + 600 active + 1 front. Sync polarity is positive.
parameter h_frontporch = 128;
parameter h_active     = 216;
parameter h_backporch  = 1016;
parameter h_total      = 1056;

parameter v_frontporch = 4;
parameter v_active     = 27;
parameter v_backporch  = 627;
parameter v_total      = 628;

//像素计数值
reg [10:0] x_cnt;
reg [9:0] y_cnt;
wire      h_valid;
wire      v_valid;

always @(posedge reset or posedge pclk) //行像素计数
    if (reset == 1'b1)
        x_cnt <= 1;
    else
    begin
        if (x_cnt == h_total)
            x_cnt <= 1;
        else
            x_cnt <= x_cnt + 11'd1;
    end

always @(posedge pclk)  //列像素计数
    if (reset == 1'b1)
        y_cnt <= 1;
    else
    begin
        if (y_cnt == v_total & x_cnt == h_total)
            y_cnt <= 1;
        else if (x_cnt == h_total)
            y_cnt <= y_cnt + 10'd1;
    end

//生成同步信号
assign hsync = (x_cnt <= h_frontporch);
assign vsync = (y_cnt <= v_frontporch);

//生成消隐信号
assign h_valid = (x_cnt > h_active) & (x_cnt <= h_backporch);
assign v_valid = (y_cnt > v_active) & (y_cnt <= v_backporch);
assign valid = h_valid & v_valid;

//计算当前有效像素坐标
assign h_addr = h_valid ? (x_cnt - 11'd217) : {10{1'b0}};
assign v_addr = v_valid ? (y_cnt - 10'd28) : {10{1'b0}};

//设置输出的颜色值
assign vga_r = vga_data[11:8];
assign vga_g = vga_data[7:4];
assign vga_b = vga_data[3:0];

endmodule

`default_nettype wire
