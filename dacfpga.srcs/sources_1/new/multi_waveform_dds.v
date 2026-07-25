`timescale 1ns / 1ps

// Three-channel waveform superposition engine.
//
// Each channel produces a signed unit waveform in the range -32768..32767.
// gain_code is the signed peak DAC-code contribution of that channel:
//   gain_code = coefficient * round(32767 * Vpp / 10000)
// For example, -2 * 1.5 Vpp -> -9830 when 10 Vpp is full scale.
//
// The three signed contributions are summed, biased by 16'h8000 and saturated
// to the unsigned 16-bit DAC range.  The datapath is pipelined for 200 MHz.
module multi_waveform_dds (
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire                 config_load,

    input  wire                 ch0_enable,
    input  wire [1:0]           ch0_waveform,
    input  wire [47:0]          ch0_phase_increment,
    input  wire signed [17:0]   ch0_gain_code,

    input  wire                 ch1_enable,
    input  wire [1:0]           ch1_waveform,
    input  wire [47:0]          ch1_phase_increment,
    input  wire signed [17:0]   ch1_gain_code,

    input  wire                 ch2_enable,
    input  wire [1:0]           ch2_waveform,
    input  wire [47:0]          ch2_phase_increment,
    input  wire signed [17:0]   ch2_gain_code,

    output reg  [15:0]          data
);
    reg [47:0] phase0;
    reg [47:0] phase1;
    reg [47:0] phase2;

    reg signed [15:0] sample0_pipe;
    reg signed [15:0] sample1_pipe;
    reg signed [15:0] sample2_pipe;
    reg signed [17:0] gain0_pipe;
    reg signed [17:0] gain1_pipe;
    reg signed [17:0] gain2_pipe;

    // Second DSP input stage enables both DSP48 input pipeline registers.
    reg signed [15:0] sample0_dsp_pipe;
    reg signed [15:0] sample1_dsp_pipe;
    reg signed [15:0] sample2_dsp_pipe;
    reg signed [17:0] gain0_dsp_pipe;
    reg signed [17:0] gain1_dsp_pipe;
    reg signed [17:0] gain2_dsp_pipe;

    reg signed [33:0] product0_pipe;
    reg signed [33:0] product1_pipe;
    reg signed [33:0] product2_pipe;

    reg signed [19:0] contribution0_pipe;
    reg signed [19:0] contribution1_pipe;
    reg signed [19:0] contribution2_pipe;
    reg signed [21:0] sum_pipe;
    reg signed [22:0] biased_pipe;

    function signed [15:0] sine_unit;
        input [7:0] angle;
        reg [5:0] index;
        reg [5:0] mirror_index;
        reg signed [15:0] magnitude;
        begin
            index = angle[5:0];
            mirror_index = 6'd63 - index;
            case (angle[6] ? mirror_index : index)
                6'd0: magnitude=16'sd0;     6'd1: magnitude=16'sd804;
                6'd2: magnitude=16'sd1608;  6'd3: magnitude=16'sd2410;
                6'd4: magnitude=16'sd3212;  6'd5: magnitude=16'sd4011;
                6'd6: magnitude=16'sd4808;  6'd7: magnitude=16'sd5602;
                6'd8: magnitude=16'sd6393;  6'd9: magnitude=16'sd7179;
                6'd10:magnitude=16'sd7962;  6'd11:magnitude=16'sd8739;
                6'd12:magnitude=16'sd9512;  6'd13:magnitude=16'sd10278;
                6'd14:magnitude=16'sd11039; 6'd15:magnitude=16'sd11793;
                6'd16:magnitude=16'sd12539; 6'd17:magnitude=16'sd13279;
                6'd18:magnitude=16'sd14010; 6'd19:magnitude=16'sd14732;
                6'd20:magnitude=16'sd15446; 6'd21:magnitude=16'sd16151;
                6'd22:magnitude=16'sd16846; 6'd23:magnitude=16'sd17530;
                6'd24:magnitude=16'sd18204; 6'd25:magnitude=16'sd18868;
                6'd26:magnitude=16'sd19519; 6'd27:magnitude=16'sd20159;
                6'd28:magnitude=16'sd20787; 6'd29:magnitude=16'sd21403;
                6'd30:magnitude=16'sd22005; 6'd31:magnitude=16'sd22594;
                6'd32:magnitude=16'sd23170; 6'd33:magnitude=16'sd23731;
                6'd34:magnitude=16'sd24279; 6'd35:magnitude=16'sd24811;
                6'd36:magnitude=16'sd25329; 6'd37:magnitude=16'sd25832;
                6'd38:magnitude=16'sd26319; 6'd39:magnitude=16'sd26790;
                6'd40:magnitude=16'sd27245; 6'd41:magnitude=16'sd27683;
                6'd42:magnitude=16'sd28105; 6'd43:magnitude=16'sd28510;
                6'd44:magnitude=16'sd28898; 6'd45:magnitude=16'sd29268;
                6'd46:magnitude=16'sd29621; 6'd47:magnitude=16'sd29956;
                6'd48:magnitude=16'sd30273; 6'd49:magnitude=16'sd30571;
                6'd50:magnitude=16'sd30852; 6'd51:magnitude=16'sd31113;
                6'd52:magnitude=16'sd31356; 6'd53:magnitude=16'sd31580;
                6'd54:magnitude=16'sd31785; 6'd55:magnitude=16'sd31971;
                6'd56:magnitude=16'sd32137; 6'd57:magnitude=16'sd32285;
                6'd58:magnitude=16'sd32412; 6'd59:magnitude=16'sd32521;
                6'd60:magnitude=16'sd32609; 6'd61:magnitude=16'sd32678;
                6'd62:magnitude=16'sd32728; default:magnitude=16'sd32757;
            endcase
            sine_unit = angle[7] ? -magnitude : magnitude;
        end
    endfunction

    function signed [15:0] waveform_unit;
        input [47:0] phase_value;
        input [1:0] wave_select;
        reg signed [16:0] temp;
        begin
            case (wave_select)
                2'd0: waveform_unit = sine_unit(phase_value[47:40]);
                2'd1: waveform_unit = phase_value[47] ? -16'sd32767 : 16'sd32767;
                2'd2: begin
                    if (phase_value[47])
                        temp = 17'sd32767 - $signed({1'b0, phase_value[46:31]});
                    else
                        temp = $signed({1'b0, phase_value[46:31]}) - 17'sd32768;
                    waveform_unit = temp[15:0];
                end
                default: begin
                    temp = $signed({1'b0, phase_value[47:32]}) - 17'sd32768;
                    waveform_unit = temp[15:0];
                end
            endcase
        end
    endfunction

    always @(posedge clk) begin
        if (!rst_n || config_load) begin
            phase0 <= 48'd0;
            phase1 <= 48'd0;
            phase2 <= 48'd0;
            sample0_pipe <= 16'sd0;
            sample1_pipe <= 16'sd0;
            sample2_pipe <= 16'sd0;
            gain0_pipe <= 18'sd0;
            gain1_pipe <= 18'sd0;
            gain2_pipe <= 18'sd0;
            sample0_dsp_pipe <= 16'sd0;
            sample1_dsp_pipe <= 16'sd0;
            sample2_dsp_pipe <= 16'sd0;
            gain0_dsp_pipe <= 18'sd0;
            gain1_dsp_pipe <= 18'sd0;
            gain2_dsp_pipe <= 18'sd0;
            product0_pipe <= 34'sd0;
            product1_pipe <= 34'sd0;
            product2_pipe <= 34'sd0;
            contribution0_pipe <= 20'sd0;
            contribution1_pipe <= 20'sd0;
            contribution2_pipe <= 20'sd0;
            sum_pipe <= 22'sd0;
            biased_pipe <= 23'sd32768;
            data <= 16'h8000;
        end else begin
            phase0 <= phase0 + ch0_phase_increment;
            phase1 <= phase1 + ch1_phase_increment;
            phase2 <= phase2 + ch2_phase_increment;

            sample0_pipe <= ch0_enable ? waveform_unit(phase0, ch0_waveform) : 16'sd0;
            sample1_pipe <= ch1_enable ? waveform_unit(phase1, ch1_waveform) : 16'sd0;
            sample2_pipe <= ch2_enable ? waveform_unit(phase2, ch2_waveform) : 16'sd0;
            gain0_pipe <= ch0_enable ? ch0_gain_code : 18'sd0;
            gain1_pipe <= ch1_enable ? ch1_gain_code : 18'sd0;
            gain2_pipe <= ch2_enable ? ch2_gain_code : 18'sd0;

            sample0_dsp_pipe <= sample0_pipe;
            sample1_dsp_pipe <= sample1_pipe;
            sample2_dsp_pipe <= sample2_pipe;
            gain0_dsp_pipe <= gain0_pipe;
            gain1_dsp_pipe <= gain1_pipe;
            gain2_dsp_pipe <= gain2_pipe;

            product0_pipe <= sample0_dsp_pipe * gain0_dsp_pipe;
            product1_pipe <= sample1_dsp_pipe * gain1_dsp_pipe;
            product2_pipe <= sample2_dsp_pipe * gain2_dsp_pipe;

            contribution0_pipe <= product0_pipe >>> 15;
            contribution1_pipe <= product1_pipe >>> 15;
            contribution2_pipe <= product2_pipe >>> 15;

            sum_pipe <= contribution0_pipe + contribution1_pipe + contribution2_pipe;
            biased_pipe <= 23'sd32768 + sum_pipe;

            if (biased_pipe < 0)
                data <= 16'h0000;
            else if (biased_pipe > 23'sd65535)
                data <= 16'hffff;
            else
                data <= biased_pipe[15:0];
        end
    end
endmodule


// Configuration selector used during the first integration stage.
// mix_preset:
//   0 = original manual single-waveform mode
//   1 = image special: Uo = -2*Ui1 + 5*Ui2
//       Ui1 = 1 kHz, 1.5 Vpp square; Ui2 = 3 kHz, 0.5 Vpp sine
//   2 = QR special: Uo = 2*Ui1 + Ui2
//       Ui1 = 4 kHz, 1 Vpp triangle; Ui2 = 1 kHz, 3 Vpp sine
//   3 = three-wave test: 1 kHz sine + 2 kHz square + 3 kHz triangle,
//       each at 1 Vpp.
module waveform_mix_config #(
    parameter integer FULL_SCALE_MVPP = 10_000
) (
    input  wire                 manual_output_enable,
    input  wire [1:0]           manual_waveform,
    input  wire [47:0]          manual_phase_increment,
    input  wire [15:0]          manual_peak_code,
    input  wire [1:0]           mix_preset,

    output reg                  output_enable,
    output reg                  ch0_enable,
    output reg [1:0]            ch0_waveform,
    output reg [47:0]           ch0_phase_increment,
    output reg signed [17:0]    ch0_gain_code,
    output reg                  ch1_enable,
    output reg [1:0]            ch1_waveform,
    output reg [47:0]           ch1_phase_increment,
    output reg signed [17:0]    ch1_gain_code,
    output reg                  ch2_enable,
    output reg [1:0]            ch2_waveform,
    output reg [47:0]           ch2_phase_increment,
    output reg signed [17:0]    ch2_gain_code
);
    // Convert a signed, coefficient-weighted amplitude in mVpp to a signed
    // DAC peak code.  Static preset calls are constant-folded by synthesis.
    function signed [17:0] weighted_mvpp_to_gain;
        input integer weighted_mvpp;
        integer magnitude_mvpp;
        integer magnitude_code;
        begin
            magnitude_mvpp = (weighted_mvpp < 0) ? -weighted_mvpp : weighted_mvpp;
            magnitude_code = (magnitude_mvpp * 32767 + FULL_SCALE_MVPP/2) /
                             FULL_SCALE_MVPP;
            if (magnitude_code > 131071)
                magnitude_code = 131071;
            weighted_mvpp_to_gain = (weighted_mvpp < 0) ?
                                    -magnitude_code : magnitude_code;
        end
    endfunction

    always @* begin
        output_enable = manual_output_enable;

        ch0_enable = 1'b1;
        ch0_waveform = manual_waveform;
        ch0_phase_increment = manual_phase_increment;
        ch0_gain_code = $signed({2'b00, manual_peak_code});

        ch1_enable = 1'b0;
        ch1_waveform = 2'd0;
        ch1_phase_increment = 48'd0;
        ch1_gain_code = 18'sd0;

        ch2_enable = 1'b0;
        ch2_waveform = 2'd0;
        ch2_phase_increment = 48'd0;
        ch2_gain_code = 18'sd0;

        case (mix_preset)
            2'd1: begin
                ch0_enable = 1'b1;
                ch0_waveform = 2'd1;                  // square
                ch0_phase_increment = 48'd1_407_374_884; // 1 kHz
                ch0_gain_code = weighted_mvpp_to_gain(-3000); // -2 * 1.5 Vpp

                ch1_enable = 1'b1;
                ch1_waveform = 2'd0;                  // sine
                ch1_phase_increment = 48'd4_222_124_651; // 3 kHz
                ch1_gain_code = weighted_mvpp_to_gain(2500);  // +5 * 0.5 Vpp
            end

            2'd2: begin
                ch0_enable = 1'b1;
                ch0_waveform = 2'd2;                  // triangle
                ch0_phase_increment = 48'd5_629_499_534; // 4 kHz
                ch0_gain_code = weighted_mvpp_to_gain(2000);  // +2 * 1 Vpp

                ch1_enable = 1'b1;
                ch1_waveform = 2'd0;                  // sine
                ch1_phase_increment = 48'd1_407_374_884; // 1 kHz
                ch1_gain_code = weighted_mvpp_to_gain(3000);  // +1 * 3 Vpp
            end

            2'd3: begin
                ch0_enable = 1'b1;
                ch0_waveform = 2'd0;
                ch0_phase_increment = 48'd1_407_374_884; // 1 kHz
                ch0_gain_code = weighted_mvpp_to_gain(1000);  // 1 Vpp

                ch1_enable = 1'b1;
                ch1_waveform = 2'd1;
                ch1_phase_increment = 48'd2_814_749_767; // 2 kHz
                ch1_gain_code = weighted_mvpp_to_gain(1000);  // 1 Vpp

                ch2_enable = 1'b1;
                ch2_waveform = 2'd2;
                ch2_phase_increment = 48'd4_222_124_651; // 3 kHz
                ch2_gain_code = weighted_mvpp_to_gain(1000);  // 1 Vpp
            end

            default: begin
                // Manual single-waveform defaults above remain active.
            end
        endcase
    end
endmodule


// Multi-bit clock-domain crossing mailbox.
// The source shadow bus is held stable while a toggle crosses to the target
// clock domain.  This avoids independently synchronising every bit of a large
// waveform configuration word.
module config_cdc_bus #(
    parameter integer WIDTH = 208
) (
    input  wire                 src_clk,
    input  wire                 src_rst_n,
    input  wire [WIDTH-1:0]     src_data,
    input  wire                 dst_clk,
    input  wire                 dst_rst_n,
    output reg  [WIDTH-1:0]     dst_data,
    output reg                  dst_update
);
    reg [WIDTH-1:0] src_shadow;
    reg [WIDTH-1:0] src_previous;
    reg src_toggle;

    (* ASYNC_REG="TRUE" *) reg dst_toggle_meta;
    (* ASYNC_REG="TRUE" *) reg dst_toggle_sync;
    reg dst_toggle_seen;

    always @(posedge src_clk) begin
        if (!src_rst_n) begin
            src_shadow <= src_data;
            src_previous <= src_data;
            src_toggle <= 1'b1;
        end else if (src_data != src_previous) begin
            src_shadow <= src_data;
            src_previous <= src_data;
            src_toggle <= ~src_toggle;
        end
    end

    always @(posedge dst_clk) begin
        if (!dst_rst_n) begin
            dst_toggle_meta <= 1'b0;
            dst_toggle_sync <= 1'b0;
            dst_toggle_seen <= 1'b0;
            dst_data <= {WIDTH{1'b0}};
            dst_update <= 1'b0;
        end else begin
            dst_toggle_meta <= src_toggle;
            dst_toggle_sync <= dst_toggle_meta;
            dst_update <= 1'b0;
            if (dst_toggle_sync != dst_toggle_seen) begin
                dst_toggle_seen <= dst_toggle_sync;
                dst_data <= src_shadow;
                dst_update <= 1'b1;
            end
        end
    end
endmodule
