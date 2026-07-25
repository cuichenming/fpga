`timescale 1ns / 1ps

module tb_k230_uart_integration;
    localparam integer CLKS_PER_BIT = 434;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg uart_rx = 1'b1;

    wire [7:0] rx_data;
    wire rx_valid;
    wire uart_frame_error;
    wire packet_valid;
    wire crc_error;
    wire [7:0] packet_type;
    wire [7:0] sequence;
    wire [7:0] source;
    wire [1:0] component_count;
    wire [7:0] flags;
    wire [7:0] sweep_percent;
    wire [7:0] action;
    wire [7:0] formula;
    wire [7:0] wave1, shape1, color1;
    wire signed [7:0] coeff1;
    wire [31:0] frequency1;
    wire [15:0] amplitude1;
    wire [7:0] wave2, shape2, color2;
    wire signed [7:0] coeff2;
    wire [31:0] frequency2;
    wire [15:0] amplitude2;
    wire [7:0] wave3, shape3, color3;
    wire signed [7:0] coeff3;
    wire [31:0] frequency3;
    wire [15:0] amplitude3;

    wire config_valid;
    wire output_enable;
    wire ch0_enable;
    wire [1:0] ch0_waveform;
    wire [47:0] ch0_phase;
    wire signed [17:0] ch0_gain;
    wire ch1_enable;
    wire [1:0] ch1_waveform;
    wire [47:0] ch1_phase;
    wire signed [17:0] ch1_gain;
    wire ch2_enable;
    wire [1:0] ch2_waveform;
    wire [47:0] ch2_phase;
    wire signed [17:0] ch2_gain;

    reg [7:0] frame0 [0:47];
    reg [7:0] frame1 [0:47];
    integer i;

    always #10 clk = ~clk;

    k230_uart_rx #(.CLK_FREQ_HZ(50_000_000), .BAUD_RATE(115_200)) u_rx (
        .clk(clk), .rst_n(rst_n), .uart_rx_i(uart_rx),
        .data_o(rx_data), .data_valid_o(rx_valid), .frame_error_o(uart_frame_error)
    );

    k230_vision_parser u_parser (
        .clk(clk), .rst_n(rst_n), .rx_data_i(rx_data), .rx_valid_i(rx_valid),
        .rx_frame_error_i(uart_frame_error), .packet_valid_o(packet_valid),
        .crc_error_o(crc_error), .packet_type_o(packet_type), .sequence_o(sequence),
        .source_o(source), .component_count_o(component_count), .flags_o(flags),
        .sweep_percent_o(sweep_percent), .action_o(action), .formula_o(formula),
        .wave1_o(wave1), .shape1_o(shape1), .color1_o(color1), .coeff1_o(coeff1),
        .frequency1_hz_o(frequency1), .amplitude1_mvpp_o(amplitude1),
        .wave2_o(wave2), .shape2_o(shape2), .color2_o(color2), .coeff2_o(coeff2),
        .frequency2_hz_o(frequency2), .amplitude2_mvpp_o(amplitude2),
        .wave3_o(wave3), .shape3_o(shape3), .color3_o(color3), .coeff3_o(coeff3),
        .frequency3_hz_o(frequency3), .amplitude3_mvpp_o(amplitude3)
    );

    k230_waveform_control u_control (
        .clk(clk), .rst_n(rst_n), .packet_valid_i(packet_valid),
        .component_count_i(component_count), .flags_i(flags),
        .wave1_i(wave1), .coeff1_i(coeff1), .frequency1_hz_i(frequency1),
        .amplitude1_mvpp_i(amplitude1), .wave2_i(wave2), .coeff2_i(coeff2),
        .frequency2_hz_i(frequency2), .amplitude2_mvpp_i(amplitude2),
        .wave3_i(wave3), .coeff3_i(coeff3), .frequency3_hz_i(frequency3),
        .amplitude3_mvpp_i(amplitude3), .config_valid_o(config_valid),
        .output_enable_o(output_enable), .ch0_enable_o(ch0_enable),
        .ch0_waveform_o(ch0_waveform), .ch0_phase_increment_o(ch0_phase),
        .ch0_gain_code_o(ch0_gain), .ch1_enable_o(ch1_enable),
        .ch1_waveform_o(ch1_waveform), .ch1_phase_increment_o(ch1_phase),
        .ch1_gain_code_o(ch1_gain), .ch2_enable_o(ch2_enable),
        .ch2_waveform_o(ch2_waveform), .ch2_phase_increment_o(ch2_phase),
        .ch2_gain_code_o(ch2_gain)
    );

    task send_uart_byte;
        input [7:0] value;
        integer bit_number;
        begin
            uart_rx = 1'b0;
            repeat (CLKS_PER_BIT) @(posedge clk);
            for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1) begin
                uart_rx = value[bit_number];
                repeat (CLKS_PER_BIT) @(posedge clk);
            end
            uart_rx = 1'b1;
            repeat (CLKS_PER_BIT) @(posedge clk);
        end
    endtask

    task send_frame0;
        begin
            for (i = 0; i < 48; i = i + 1)
                send_uart_byte(frame0[i]);
        end
    endtask

    task send_frame1;
        begin
            for (i = 0; i < 48; i = i + 1)
                send_uart_byte(frame1[i]);
        end
    endtask

    initial begin
        frame0[0] = 8'hA5;
        frame0[1] = 8'h5A;
        frame0[2] = 8'h01;
        frame0[3] = 8'h01;
        frame0[4] = 8'h01;
        frame0[5] = 8'h01;
        frame0[6] = 8'h01;
        frame0[7] = 8'h03;
        frame0[8] = 8'h00;
        frame0[9] = 8'h00;
        frame0[10] = 8'h00;
        frame0[11] = 8'h00;
        frame0[12] = 8'h01;
        frame0[13] = 8'h01;
        frame0[14] = 8'h02;
        frame0[15] = 8'h01;
        frame0[16] = 8'hE8;
        frame0[17] = 8'h03;
        frame0[18] = 8'h00;
        frame0[19] = 8'h00;
        frame0[20] = 8'hE8;
        frame0[21] = 8'h03;
        frame0[22] = 8'h00;
        frame0[23] = 8'h00;
        frame0[24] = 8'h00;
        frame0[25] = 8'h00;
        frame0[26] = 8'h00;
        frame0[27] = 8'h00;
        frame0[28] = 8'h00;
        frame0[29] = 8'h00;
        frame0[30] = 8'h00;
        frame0[31] = 8'h00;
        frame0[32] = 8'h00;
        frame0[33] = 8'h00;
        frame0[34] = 8'h00;
        frame0[35] = 8'h00;
        frame0[36] = 8'h00;
        frame0[37] = 8'h00;
        frame0[38] = 8'h00;
        frame0[39] = 8'h00;
        frame0[40] = 8'h00;
        frame0[41] = 8'h00;
        frame0[42] = 8'h00;
        frame0[43] = 8'h00;
        frame0[44] = 8'h00;
        frame0[45] = 8'h15;
        frame0[46] = 8'h0D;
        frame0[47] = 8'h0A;
        frame1[0] = 8'hA5;
        frame1[1] = 8'h5A;
        frame1[2] = 8'h01;
        frame1[3] = 8'h03;
        frame1[4] = 8'h02;
        frame1[5] = 8'h05;
        frame1[6] = 8'h02;
        frame1[7] = 8'h07;
        frame1[8] = 8'h00;
        frame1[9] = 8'h00;
        frame1[10] = 8'h02;
        frame1[11] = 8'h00;
        frame1[12] = 8'h02;
        frame1[13] = 8'h00;
        frame1[14] = 8'h00;
        frame1[15] = 8'hFE;
        frame1[16] = 8'hE8;
        frame1[17] = 8'h03;
        frame1[18] = 8'h00;
        frame1[19] = 8'h00;
        frame1[20] = 8'hDC;
        frame1[21] = 8'h05;
        frame1[22] = 8'h01;
        frame1[23] = 8'h00;
        frame1[24] = 8'h00;
        frame1[25] = 8'h05;
        frame1[26] = 8'hB8;
        frame1[27] = 8'h0B;
        frame1[28] = 8'h00;
        frame1[29] = 8'h00;
        frame1[30] = 8'hF4;
        frame1[31] = 8'h01;
        frame1[32] = 8'h00;
        frame1[33] = 8'h00;
        frame1[34] = 8'h00;
        frame1[35] = 8'h00;
        frame1[36] = 8'h00;
        frame1[37] = 8'h00;
        frame1[38] = 8'h00;
        frame1[39] = 8'h00;
        frame1[40] = 8'h00;
        frame1[41] = 8'h00;
        frame1[42] = 8'h00;
        frame1[43] = 8'h00;
        frame1[44] = 8'h00;
        frame1[45] = 8'hE2;
        frame1[46] = 8'h0D;
        frame1[47] = 8'h0A;
        repeat (20) @(posedge clk);
        rst_n = 1'b1;
        repeat (20) @(posedge clk);

        send_frame0();
        repeat (10) @(posedge clk);
        if (!config_valid || !output_enable || !ch0_enable || ch1_enable || ch2_enable)
            $fatal(1, "yellow-circle enable/count mismatch");
        if ((ch0_waveform != 2'd0) || (ch0_phase != 48'd1_407_375_000) ||
            (ch0_gain != 18'sd3277))
            $fatal(1, "yellow-circle DDS conversion mismatch");

        send_frame1();
        repeat (10) @(posedge clk);
        if (!config_valid || !output_enable || !ch0_enable || !ch1_enable || ch2_enable)
            $fatal(1, "virus formula enable/count mismatch");
        if ((ch0_waveform != 2'd1) || (ch0_phase != 48'd1_407_375_000) ||
            (ch0_gain != -18'sd9830))
            $fatal(1, "virus channel 0 mismatch");
        if ((ch1_waveform != 2'd0) || (ch1_phase != 48'd4_222_125_000) ||
            (ch1_gain != 18'sd8192))
            $fatal(1, "virus channel 1 mismatch");

        $display("PASS: K230 UART, CRC parser and DDS control conversion");
        $finish;
    end
endmodule
