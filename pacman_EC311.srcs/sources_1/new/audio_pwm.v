`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// audio_pwm.v  --  square-wave sound effects for the Nexys A7 mono jack (Role 5)
//
// sound_cmd is 0 most of the time; a non-zero value for one clk starts that
// effect. A new effect replaces the one playing if its number is the same or
// higher (so a pellet blip never cuts off the death sound). All tunes are
// original.
//
//   1 pellet   2 power pellet   3 enemy eaten   4 death
//   5 level clear   6 start jingle   7 menu click
//
// Each effect is a list of notes {half_period, ms}; half_period is in clks
// (100e6 / (2 * f)), 0 = rest, and a note with ms = 0 ends the effect.
//
// Board hookup (done in top.v): the Nexys A7 audio filter wants an open-drain
// signal, so the pin is driven low for 0 and left floating (pulled up) for 1:
//     assign AUD_PWM = pwm_out ? 1'bz : 1'b0;   assign AUD_SD = 1'b1;
// While the tone is high the output is itself a 390 kHz PWM at VOLUME/256
// duty, which the board's low-pass filter turns into a lower amplitude.
// -----------------------------------------------------------------------------
module audio_pwm #(
    parameter       CLKS_PER_MS = 100000,
    parameter [7:0] VOLUME      = 8'd96
) (
    input  wire       clk,
    input  wire       rst,
    input  wire [2:0] sound_cmd,
    output wire       pwm_out,
    output wire       playing
);
    // note frequencies as half periods at 100 MHz
    localparam [17:0] REST = 18'd0,
        D4 = 18'd170068, F4 = 18'd143266, A4 = 18'd113636,
        C5 = 18'd95602,  D5 = 18'd85179,  E5 = 18'd75873, F5 = 18'd71633,
        G5 = 18'd63776,  A5 = 18'd56818,  B5 = 18'd50607,
        C6 = 18'd47755,  E6 = 18'd37908,  G6 = 18'd31888;

    // {half_period[17:0], ms[7:0]} for sound s, note n
    function [25:0] note(input [2:0] s, input [3:0] n);
        begin
            note = 26'd0;
            case ({s, n})
                // 1: pellet blip
                {3'd1, 4'd0}: note = {E6, 8'd25};
                // 2: power pellet, rising arpeggio
                {3'd2, 4'd0}: note = {C5, 8'd45};
                {3'd2, 4'd1}: note = {E5, 8'd45};
                {3'd2, 4'd2}: note = {G5, 8'd45};
                {3'd2, 4'd3}: note = {C6, 8'd70};
                // 3: enemy eaten, quick upward run
                {3'd3, 4'd0}: note = {G5, 8'd30};
                {3'd3, 4'd1}: note = {C6, 8'd30};
                {3'd3, 4'd2}: note = {E6, 8'd30};
                {3'd3, 4'd3}: note = {G6, 8'd70};
                // 4: death, falling
                {3'd4, 4'd0}: note = {A5, 8'd90};
                {3'd4, 4'd1}: note = {F5, 8'd90};
                {3'd4, 4'd2}: note = {D5, 8'd90};
                {3'd4, 4'd3}: note = {A4, 8'd90};
                {3'd4, 4'd4}: note = {F4, 8'd90};
                {3'd4, 4'd5}: note = {D4, 8'd250};
                // 5: level clear
                {3'd5, 4'd0}: note = {C5, 8'd90};
                {3'd5, 4'd1}: note = {E5, 8'd90};
                {3'd5, 4'd2}: note = {G5, 8'd90};
                {3'd5, 4'd3}: note = {C6, 8'd90};
                {3'd5, 4'd4}: note = {REST, 8'd60};
                {3'd5, 4'd5}: note = {G5, 8'd80};
                {3'd5, 4'd6}: note = {C6, 8'd250};
                // 6: start jingle
                {3'd6, 4'd0}: note = {E5, 8'd140};
                {3'd6, 4'd1}: note = {G5, 8'd140};
                {3'd6, 4'd2}: note = {A5, 8'd140};
                {3'd6, 4'd3}: note = {REST, 8'd70};
                {3'd6, 4'd4}: note = {G5, 8'd140};
                {3'd6, 4'd5}: note = {E5, 8'd140};
                {3'd6, 4'd6}: note = {B5, 8'd140};
                {3'd6, 4'd7}: note = {C6, 8'd250};
                // 7: menu click
                {3'd7, 4'd0}: note = {C6, 8'd30};
                default: note = 26'd0;
            endcase
        end
    endfunction

    reg [2:0]  sound = 3'd0;          // 0 = silent
    reg [3:0]  idx   = 4'd0;          // note number
    reg [7:0]  ms_left = 8'd0;
    reg [16:0] ms_cnt  = 17'd0;
    reg [17:0] tone_cnt = 18'd0;
    reg        square = 1'b0;
    reg [7:0]  pwm_cnt = 8'd0;

    wire [25:0] cur  = note(sound, idx);
    wire [17:0] half = cur[25:8];
    wire [25:0] nxt  = note(sound, idx + 4'd1);
    wire [25:0] first = note(sound_cmd, 4'd0);

    assign playing = (sound != 3'd0);

    always @(posedge clk) begin
        pwm_cnt <= pwm_cnt + 8'd1;
        if (rst) begin
            sound <= 3'd0;
            square <= 1'b0;
        end else if (sound_cmd != 3'd0 && sound_cmd >= sound) begin
            // start a new effect
            sound    <= sound_cmd;
            idx      <= 4'd0;
            ms_left  <= first[7:0];
            ms_cnt   <= 17'd0;
            tone_cnt <= 18'd0;
            square   <= 1'b0;
        end else if (sound != 3'd0) begin
            // tone generator
            if (half == 18'd0) begin
                square   <= 1'b0;
                tone_cnt <= 18'd0;
            end else if (tone_cnt >= half - 18'd1) begin
                square   <= ~square;
                tone_cnt <= 18'd0;
            end else
                tone_cnt <= tone_cnt + 18'd1;
            // note timer
            if (ms_cnt == CLKS_PER_MS - 1) begin
                ms_cnt <= 17'd0;
                if (ms_left <= 8'd1) begin
                    if (nxt[7:0] == 8'd0)
                        sound <= 3'd0;               // effect finished
                    else begin
                        idx     <= idx + 4'd1;
                        ms_left <= nxt[7:0];
                    end
                end else
                    ms_left <= ms_left - 8'd1;
            end else
                ms_cnt <= ms_cnt + 17'd1;
        end
    end

    assign pwm_out = playing && square && (pwm_cnt < VOLUME);
endmodule
