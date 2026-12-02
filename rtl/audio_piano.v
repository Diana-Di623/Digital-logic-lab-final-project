`timescale 1ns / 1ps
`default_nettype none
//==========================================================================
// audio_piano.v -- PS/2 单音电子琴 + 8 位 PWM 音频输出
//
// 键位（PS/2 set-2 扫描码）：A S D F G H J K -> C5 D5 E5 F5 G5 A5 B5 C6
// - / = 分别降低/提高音量，共 0%、25%、50%、75%、100% 五档。
// key_clk 域记录按下/松开状态；audio_clk 域以 48 kHz 更新 DDS 样本，
// 以 100 MHz / 256 = 390.625 kHz 输出 PWM。正弦峰值限制为 40/128，
// 避免耳机初次测试时音量过大。
//==========================================================================
module audio_piano #(
    parameter integer AUDIO_CLK_HZ = 100_000_000,
    parameter integer SAMPLE_HZ    = 48_000
) (
    input  wire       key_clk,
    input  wire       key_rst,
    input  wire [7:0] scan_code,
    input  wire       scan_valid,
    input  wire       audio_clk,
    input  wire       audio_rst,
    output wire       aud_pwm,
    output wire       aud_sd
);

    //------------------------------------------------------------------
    // PS/2 按键状态（25 MHz 域）
    //------------------------------------------------------------------
    function [3:0] note_from_scan;
        input [7:0] code;
        begin
            case (code)
                8'h1C: note_from_scan = {1'b1, 3'd0}; // A: C5
                8'h1B: note_from_scan = {1'b1, 3'd1}; // S: D5
                8'h23: note_from_scan = {1'b1, 3'd2}; // D: E5
                8'h2B: note_from_scan = {1'b1, 3'd3}; // F: F5
                8'h34: note_from_scan = {1'b1, 3'd4}; // G: G5
                8'h33: note_from_scan = {1'b1, 3'd5}; // H: A5
                8'h3B: note_from_scan = {1'b1, 3'd6}; // J: B5
                8'h42: note_from_scan = {1'b1, 3'd7}; // K: C6
                default: note_from_scan = 4'b0000;
            endcase
        end
    endfunction

    // 松开当前音时，从仍按住的琴键中选一个继续发声。
    function [3:0] pick_held_note;
        input [7:0] held;
        begin
            if      (held[7]) pick_held_note = {1'b1, 3'd7};
            else if (held[6]) pick_held_note = {1'b1, 3'd6};
            else if (held[5]) pick_held_note = {1'b1, 3'd5};
            else if (held[4]) pick_held_note = {1'b1, 3'd4};
            else if (held[3]) pick_held_note = {1'b1, 3'd3};
            else if (held[2]) pick_held_note = {1'b1, 3'd2};
            else if (held[1]) pick_held_note = {1'b1, 3'd1};
            else if (held[0]) pick_held_note = {1'b1, 3'd0};
            else              pick_held_note = 4'b0000;
        end
    endfunction

    reg        break_pending;
    reg        ext_pending;
    reg  [7:0] held_keys;
    reg  [2:0] current_note;
    reg        note_active;
    reg  [2:0] volume_level;

    wire [3:0] mapped_note = note_from_scan(scan_code);
    wire [7:0] held_after_release =
        held_keys & ~(8'b0000_0001 << mapped_note[2:0]);
    wire [3:0] fallback_note = pick_held_note(held_after_release);

    always @(posedge key_clk) begin
        if (key_rst) begin
            break_pending <= 1'b0;
            ext_pending   <= 1'b0;
            held_keys     <= 8'b0;
            current_note  <= 3'd0;
            note_active   <= 1'b0;
            volume_level  <= 3'd2;
        end else if (scan_valid) begin
            if (scan_code == 8'hE0) begin
                ext_pending <= 1'b1;
            end else if (scan_code == 8'hF0) begin
                break_pending <= 1'b1;
            end else begin
                // 琴键均为非扩展键；扩展键仍需消费完整前缀序列。
                if (!ext_pending && !break_pending && (scan_code == 8'h4E)) begin
                    if (volume_level != 3'd0)
                        volume_level <= volume_level - 3'd1;
                end else if (!ext_pending && !break_pending && (scan_code == 8'h55)) begin
                    if (volume_level != 3'd4)
                        volume_level <= volume_level + 3'd1;
                end else if (!ext_pending && mapped_note[3]) begin
                    if (break_pending) begin
                        held_keys[mapped_note[2:0]] <= 1'b0;
                        if (note_active && (current_note == mapped_note[2:0])) begin
                            note_active  <= fallback_note[3];
                            current_note <= fallback_note[2:0];
                        end
                    end else begin
                        held_keys[mapped_note[2:0]] <= 1'b1;
                        current_note <= mapped_note[2:0];
                        note_active  <= 1'b1;
                    end
                end
                break_pending <= 1'b0;
                ext_pending   <= 1'b0;
            end
        end
    end

    //------------------------------------------------------------------
    // 跨时钟域：琴键状态在按键间保持稳定，打包后做两级同步。
    //------------------------------------------------------------------
    wire [3:0] key_note_bus = {note_active, current_note};
    (* ASYNC_REG = "TRUE" *) reg [3:0] note_meta;
    (* ASYNC_REG = "TRUE" *) reg [3:0] note_sync;
    (* ASYNC_REG = "TRUE" *) reg [2:0] volume_meta;
    (* ASYNC_REG = "TRUE" *) reg [2:0] volume_sync;
    always @(posedge audio_clk) begin
        if (audio_rst) begin
            note_meta <= 4'b0;
            note_sync <= 4'b0;
            volume_meta <= 3'd2;
            volume_sync <= 3'd2;
        end else begin
            note_meta <= key_note_bus;
            note_sync <= note_meta;
            volume_meta <= volume_level;
            volume_sync <= volume_meta;
        end
    end

    //------------------------------------------------------------------
    // 48 kHz 分数分频 + 16 位相位累加器
    //------------------------------------------------------------------
    localparam integer SAMPLE_STEP = SAMPLE_HZ;
    localparam integer SAMPLE_WRAP = AUDIO_CLK_HZ - SAMPLE_HZ;
    reg [31:0] sample_rate_acc;
    wire sample_tick = (sample_rate_acc >= SAMPLE_WRAP);

    function [15:0] phase_step;
        input [2:0] note;
        begin
            // round(f * 65536 / 48000)
            case (note)
                3'd0: phase_step = 16'd714;  // C5  523.25 Hz
                3'd1: phase_step = 16'd802;  // D5  587.33 Hz
                3'd2: phase_step = 16'd900;  // E5  659.26 Hz
                3'd3: phase_step = 16'd954;  // F5  698.46 Hz
                3'd4: phase_step = 16'd1070; // G5  783.99 Hz
                3'd5: phase_step = 16'd1201; // A5  880.00 Hz
                3'd6: phase_step = 16'd1349; // B5  987.77 Hz
                default: phase_step = 16'd1429; // C6 1046.50 Hz
            endcase
        end
    endfunction

    // 四分之一波查找表；另外三个象限通过镜像和符号得到。
    function [6:0] sine_mag;
        input [5:0] index;
        begin
            case (index)
                6'd0: sine_mag = 7'd0;
                6'd1: sine_mag = 7'd1;
                6'd2: sine_mag = 7'd2;
                6'd3: sine_mag = 7'd3;
                6'd4: sine_mag = 7'd4;
                6'd5: sine_mag = 7'd5;
                6'd6: sine_mag = 7'd6;
                6'd7: sine_mag = 7'd7;
                6'd8: sine_mag = 7'd8;
                6'd9: sine_mag = 7'd9;
                6'd10: sine_mag = 7'd10;
                6'd11: sine_mag = 7'd11;
                6'd12: sine_mag = 7'd12;
                6'd13: sine_mag = 7'd13;
                6'd14: sine_mag = 7'd14;
                6'd15: sine_mag = 7'd15;
                6'd16: sine_mag = 7'd16;
                6'd17: sine_mag = 7'd17;
                6'd18: sine_mag = 7'd18;
                6'd19: sine_mag = 7'd18;
                6'd20: sine_mag = 7'd19;
                6'd21: sine_mag = 7'd20;
                6'd22: sine_mag = 7'd21;
                6'd23: sine_mag = 7'd22;
                6'd24: sine_mag = 7'd23;
                6'd25: sine_mag = 7'd23;
                6'd26: sine_mag = 7'd24;
                6'd27: sine_mag = 7'd25;
                6'd28: sine_mag = 7'd26;
                6'd29: sine_mag = 7'd26;
                6'd30: sine_mag = 7'd27;
                6'd31: sine_mag = 7'd28;
                6'd32: sine_mag = 7'd29;
                6'd33: sine_mag = 7'd29;
                6'd34: sine_mag = 7'd30;
                6'd35: sine_mag = 7'd31;
                6'd36: sine_mag = 7'd31;
                6'd37: sine_mag = 7'd32;
                6'd38: sine_mag = 7'd32;
                6'd39: sine_mag = 7'd33;
                6'd40: sine_mag = 7'd34;
                6'd41: sine_mag = 7'd34;
                6'd42: sine_mag = 7'd35;
                6'd43: sine_mag = 7'd35;
                6'd44: sine_mag = 7'd36;
                6'd45: sine_mag = 7'd36;
                6'd46: sine_mag = 7'd36;
                6'd47: sine_mag = 7'd37;
                6'd48: sine_mag = 7'd37;
                6'd49: sine_mag = 7'd37;
                6'd50: sine_mag = 7'd38;
                6'd51: sine_mag = 7'd38;
                6'd52: sine_mag = 7'd38;
                6'd53: sine_mag = 7'd39;
                6'd54: sine_mag = 7'd39;
                6'd55: sine_mag = 7'd39;
                6'd56: sine_mag = 7'd39;
                6'd57: sine_mag = 7'd39;
                6'd58: sine_mag = 7'd40;
                6'd59: sine_mag = 7'd40;
                6'd60: sine_mag = 7'd40;
                6'd61: sine_mag = 7'd40;
                6'd62: sine_mag = 7'd40;
                default: sine_mag = 7'd40;
            endcase
        end
    endfunction

    reg [15:0] phase_acc;
    reg [2:0]  playing_note;
    reg [7:0]  pwm_sample;
    wire [7:0] phase_index = phase_acc[15:8];
    wire [5:0] lut_index = phase_index[6] ? ~phase_index[5:0]
                                                : phase_index[5:0];
    wire [6:0] magnitude = sine_mag(lut_index);
    wire [6:0] volume_magnitude =
        (volume_sync == 3'd0) ? 7'd0 :
        (volume_sync == 3'd1) ? (magnitude >> 2) :
        (volume_sync == 3'd2) ? (magnitude >> 1) :
        (volume_sync == 3'd3) ? (magnitude - (magnitude >> 2)) :
                                magnitude;
    wire [7:0] sine_sample = phase_index[7] ? (8'd128 - volume_magnitude)
                                            : (8'd128 + volume_magnitude);

    always @(posedge audio_clk) begin
        if (audio_rst) begin
            sample_rate_acc <= 32'd0;
            phase_acc       <= 16'd0;
            playing_note    <= 3'd0;
            pwm_sample      <= 8'd128;
        end else begin
            if (sample_tick)
                sample_rate_acc <= sample_rate_acc - SAMPLE_WRAP;
            else
                sample_rate_acc <= sample_rate_acc + SAMPLE_STEP;

            if (sample_tick) begin
                if (!note_sync[3]) begin
                    phase_acc  <= 16'd0;
                    pwm_sample <= 8'd128;
                end else if (playing_note != note_sync[2:0]) begin
                    playing_note <= note_sync[2:0];
                    phase_acc    <= 16'd0;
                    pwm_sample   <= 8'd128;
                end else begin
                    phase_acc  <= phase_acc + phase_step(note_sync[2:0]);
                    pwm_sample <= sine_sample;
                end
            end
        end
    end

    //------------------------------------------------------------------
    // 8 位 PWM：100 MHz / 256 = 390.625 kHz
    //------------------------------------------------------------------
    reg [7:0] pwm_counter;
    always @(posedge audio_clk) begin
        if (audio_rst) pwm_counter <= 8'd0;
        else           pwm_counter <= pwm_counter + 8'd1;
    end

    assign aud_pwm = (pwm_counter < pwm_sample);
    assign aud_sd  = ~audio_rst; // 释放复位后使能板载音频放大器

endmodule

`default_nettype wire
