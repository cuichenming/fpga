`timescale 1ns / 1ps

// Converts decoded K230 fields to the configuration format already used by
// multi_waveform_dds.  K230 waveform codes are 1=sine, 2=square,
// 3=triangle, 4=sawtooth; the DDS uses 0..3.
module k230_waveform_control #(
    parameter integer DAC_SAMPLE_RATE_HZ = 200_000_000,
    parameter integer FULL_SCALE_MVPP    = 10_000
) (
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire                 packet_valid_i,
    input  wire [1:0]           component_count_i,
    input  wire [7:0]           flags_i,

    input  wire [7:0]           wave1_i,
    input  wire signed [7:0]    coeff1_i,
    input  wire [31:0]          frequency1_hz_i,
    input  wire [15:0]          amplitude1_mvpp_i,
    input  wire [7:0]           wave2_i,
    input  wire signed [7:0]    coeff2_i,
    input  wire [31:0]          frequency2_hz_i,
    input  wire [15:0]          amplitude2_mvpp_i,
    input  wire [7:0]           wave3_i,
    input  wire signed [7:0]    coeff3_i,
    input  wire [31:0]          frequency3_hz_i,
    input  wire [15:0]          amplitude3_mvpp_i,

    output reg                  config_valid_o,
    output reg                  output_enable_o,
    output reg                  ch0_enable_o,
    output reg [1:0]            ch0_waveform_o,
    output reg [47:0]           ch0_phase_increment_o,
    output reg signed [17:0]    ch0_gain_code_o,
    output reg                  ch1_enable_o,
    output reg [1:0]            ch1_waveform_o,
    output reg [47:0]           ch1_phase_increment_o,
    output reg signed [17:0]    ch1_gain_code_o,
    output reg                  ch2_enable_o,
    output reg [1:0]            ch2_waveform_o,
    output reg [47:0]           ch2_phase_increment_o,
    output reg signed [17:0]    ch2_gain_code_o
);
    // round(2^48 / 200 MHz).  The parameter is kept for documentation; this
    // design's MMCM produces the fixed 200 MHz DDS clock used by dac.v.
    localparam [31:0] PHASE_PER_HZ = 32'd1_407_375;

    function [1:0] map_waveform;
        input [7:0] wave_code;
        begin
            case (wave_code)
                8'd1: map_waveform = 2'd0;
                8'd2: map_waveform = 2'd1;
                8'd3: map_waveform = 2'd2;
                8'd4: map_waveform = 2'd3;
                default: map_waveform = 2'd0;
            endcase
        end
    endfunction

    function waveform_is_valid;
        input [7:0] wave_code;
        begin
            waveform_is_valid = (wave_code >= 8'd1) && (wave_code <= 8'd4);
        end
    endfunction

    function [47:0] frequency_to_phase;
        input [31:0] frequency_hz;
        reg [63:0] product;
        begin
            product = {32'd0, frequency_hz} * {32'd0, PHASE_PER_HZ};
            if (product > 64'h0000_FFFF_FFFF_FFFF)
                frequency_to_phase = 48'hFFFF_FFFF_FFFF;
            else
                frequency_to_phase = product[47:0];
        end
    endfunction

    function signed [17:0] weighted_mvpp_to_gain;
        input signed [7:0] coefficient;
        input [15:0] amplitude_mvpp;
        reg signed [63:0] weighted_mvpp;
        reg [63:0] magnitude_mvpp;
        reg [63:0] magnitude_code;
        begin
            weighted_mvpp = $signed({{56{coefficient[7]}}, coefficient}) *
                            $signed({48'd0, amplitude_mvpp});
            if (weighted_mvpp < 0)
                magnitude_mvpp = -weighted_mvpp;
            else
                magnitude_mvpp = weighted_mvpp;

            magnitude_code = (magnitude_mvpp * 64'd32767 + FULL_SCALE_MVPP/2) /
                             FULL_SCALE_MVPP;
            if (magnitude_code > 64'd131071)
                magnitude_code = 64'd131071;

            if (weighted_mvpp < 0)
                weighted_mvpp_to_gain = -$signed(magnitude_code[17:0]);
            else
                weighted_mvpp_to_gain = $signed(magnitude_code[17:0]);
        end
    endfunction

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            config_valid_o <= 1'b0;
            output_enable_o <= 1'b0;
            ch0_enable_o <= 1'b0;
            ch0_waveform_o <= 2'd0;
            ch0_phase_increment_o <= 48'd0;
            ch0_gain_code_o <= 18'sd0;
            ch1_enable_o <= 1'b0;
            ch1_waveform_o <= 2'd0;
            ch1_phase_increment_o <= 48'd0;
            ch1_gain_code_o <= 18'sd0;
            ch2_enable_o <= 1'b0;
            ch2_waveform_o <= 2'd0;
            ch2_phase_increment_o <= 48'd0;
            ch2_gain_code_o <= 18'sd0;
        end else if (packet_valid_i) begin
            config_valid_o <= flags_i[1];
            output_enable_o <= flags_i[1] && flags_i[0];

            ch0_enable_o <= flags_i[1] && (component_count_i >= 2'd1) &&
                            waveform_is_valid(wave1_i) &&
                            (frequency1_hz_i != 0) && (amplitude1_mvpp_i != 0);
            ch0_waveform_o <= map_waveform(wave1_i);
            ch0_phase_increment_o <= frequency_to_phase(frequency1_hz_i);
            ch0_gain_code_o <= weighted_mvpp_to_gain(coeff1_i, amplitude1_mvpp_i);

            ch1_enable_o <= flags_i[1] && (component_count_i >= 2'd2) &&
                            waveform_is_valid(wave2_i) &&
                            (frequency2_hz_i != 0) && (amplitude2_mvpp_i != 0);
            ch1_waveform_o <= map_waveform(wave2_i);
            ch1_phase_increment_o <= frequency_to_phase(frequency2_hz_i);
            ch1_gain_code_o <= weighted_mvpp_to_gain(coeff2_i, amplitude2_mvpp_i);

            ch2_enable_o <= flags_i[1] && (component_count_i >= 2'd3) &&
                            waveform_is_valid(wave3_i) &&
                            (frequency3_hz_i != 0) && (amplitude3_mvpp_i != 0);
            ch2_waveform_o <= map_waveform(wave3_i);
            ch2_phase_increment_o <= frequency_to_phase(frequency3_hz_i);
            ch2_gain_code_o <= weighted_mvpp_to_gain(coeff3_i, amplitude3_mvpp_i);
        end
    end
endmodule
