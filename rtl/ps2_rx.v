`timescale 1ns / 1ps
`default_nettype none
//==========================================================================
// ps2_rx.v —— PS/2 帧接收器
//
// 基于 win 端 lab00 工程里的 ps2_keyboard 子模块改写：
//   1) 保留：ps2_clk 三级同步取下降沿采样、11 位帧（起始 0 + 8 数据 + 奇校验 +
//      停止 1）、起始/停止/校验全过才收。
//   2) 改：去掉 FIFO 与 ready/nextdata_n 握手，改成**单脉冲 valid**；
//      每收到一个合法帧就吐一次 code，重复的 make code 不会丢（长按重复依赖它）。
//   3) 加：总线空闲检测 —— ps2_clk 连续高电平 > 100us 就强制把位计数清零。
//      原实现没有这个，坏一帧后计数从下一拍继续数，会整体错位且永不自愈。
//   4) 加：is_break / is_ext 标志，把 F0 / E0 前缀吐给解码器，不在接收器里藏状态。
//
// 复位：rst 高有效（与 ps2_keyboard 的 clrn 一致），外层统一 rst_n 取反后接入。
//==========================================================================
module ps2_rx (
    input  wire       clk,        // 100MHz
    input  wire       rst,        // 高有效
    input  wire       ps2_clk,
    input  wire       ps2_data,
    output reg  [7:0] code,       // 扫描码（make/break 原样）
    output reg        valid,      // 收到合法帧，单脉冲
    output reg        is_break,   // 本帧是断码前缀 F0
    output reg        is_ext      // 本帧是扩展前缀 E0
);

    //------------------------------------------------------------------
    // ps2_clk / ps2_data 都做三级同步（跨时钟域输入必须同步！）
    // 之前只同步了 clk，data 直接采样 ⇒ 真键盘上会读错位
    //------------------------------------------------------------------
    reg [2:0] clk_sync;
    reg [2:0] data_sync;
    always @(posedge clk) begin
        clk_sync  <= {clk_sync[1:0],  ps2_clk};
        data_sync <= {data_sync[1:0], ps2_data};
    end

    wire sampling   = clk_sync[2] & ~clk_sync[1];
    wire ps2_data_s = data_sync[2];      // 同步后的数据位

    //------------------------------------------------------------------
    // 位计数与帧判断 + 总线空闲检测（合并进同一个 always）
    // 空闲检测：ps2_clk 连续高 > 500us（25MHz -> 12500 拍）就强制清零位计数。
    // 注意：PS/2 最慢时钟 10kHz（位宽 100us），阈值必须远大于位宽，
    // 否则慢键盘的帧内高电平会被误判为"总线空闲"→ 清 count → 整帧错位。
    //------------------------------------------------------------------
    reg [9:0]  buffer;   // 起始 + 8 数据 + 校验
    reg [3:0]  count;
    reg [13:0] idle_cnt;
    wire       idle = (idle_cnt >= 14'd12500);

    always @(posedge clk) begin
        if (rst) begin
            buffer   <= 10'd0;
            count    <= 4'd0;
            code     <= 8'd0;
            valid    <= 1'b0;
            is_break <= 1'b0;
            is_ext   <= 1'b0;
            idle_cnt <= 14'd0;
        end else begin
            valid <= 1'b0;              // 默认单脉冲

            // 空闲计数：ps2_clk 高电平期间累加，低电平**或采样时**清零。
            // 采样时必须清零：否则下降沿后 clk_sync[2] 还要两拍才落，
            // idle 会在采样后的下一拍把刚记的 count 抹掉（起始位被吃掉）。
            if (sampling || !clk_sync[2])
                idle_cnt <= 14'd0;
            else if (!idle)
                idle_cnt <= idle_cnt + 14'd1;

            if (sampling) begin
                // 采样优先于空闲清零
                if (count == 4'd10) begin
                    // 第 11 拍：检查起始位、停止位、奇校验
                    if ((buffer[0] == 1'b0) && (ps2_data_s == 1'b1) && (^buffer[9:1])) begin
                        code     <= buffer[8:1];
                        is_break <= (buffer[8:1] == 8'hF0);
                        is_ext   <= (buffer[8:1] == 8'hE0);
                        valid    <= 1'b1;
                    end
                    count <= 4'd0;
                end else begin
                    buffer[count] <= ps2_data_s;
                    count <= count + 4'd1;
                end
            end else if (idle) begin
                // 总线空闲：重新对齐帧边界
                count <= 4'd0;
            end
        end
    end

endmodule

`default_nettype wire
