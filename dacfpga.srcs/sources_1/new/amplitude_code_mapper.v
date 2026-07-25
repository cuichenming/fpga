`timescale 1ns / 1ps

// Maps a requested output amplitude in mVpp to the signed DDS peak code.
// FULL_SCALE_MVPP is the amplitude represented by full-scale DAC code.
//
// Bench mode (raw DA output measured about 800 mVpp): FULL_SCALE_MVPP = 800
// Final system after an external x12.5 amplifier:      FULL_SCALE_MVPP = 10000
module amplitude_code_mapper #(
    parameter integer FULL_SCALE_MVPP = 800
) (
    input  wire [15:0] amplitude_mvpp,
    output wire [15:0] peak_code
);
    // The conversion is static calibration data.  Building it as a ROM avoids
    // placing an unpipelined multiplier/divider in the 50 MHz control path.
    reg [15:0] code_lut [0:FULL_SCALE_MVPP];
    integer lut_index;

    initial begin
        for (lut_index = 0; lut_index <= FULL_SCALE_MVPP;
             lut_index = lut_index + 1)
            code_lut[lut_index] =
                (lut_index * 32767 + (FULL_SCALE_MVPP / 2)) /
                FULL_SCALE_MVPP;
    end

    assign peak_code = (amplitude_mvpp == 0) ? 16'd0 :
                       (amplitude_mvpp >= FULL_SCALE_MVPP) ? 16'd32767 :
                       code_lut[amplitude_mvpp];
endmodule
