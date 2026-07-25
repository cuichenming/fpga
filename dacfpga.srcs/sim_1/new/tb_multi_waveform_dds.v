`timescale 1ns / 1ps

module tb_multi_waveform_dds;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg config_load = 1'b0;

    reg ch0_enable;
    reg [1:0] ch0_waveform;
    reg [47:0] ch0_phase_increment;
    reg signed [17:0] ch0_gain_code;
    reg ch1_enable;
    reg [1:0] ch1_waveform;
    reg [47:0] ch1_phase_increment;
    reg signed [17:0] ch1_gain_code;
    reg ch2_enable;
    reg [1:0] ch2_waveform;
    reg [47:0] ch2_phase_increment;
    reg signed [17:0] ch2_gain_code;
    wire [15:0] data;

    integer i;
    integer minimum;
    integer maximum;
    integer saw_zero;
    integer saw_full;

    multi_waveform_dds dut (
        .clk(clk), .rst_n(rst_n), .config_load(config_load),
        .ch0_enable(ch0_enable), .ch0_waveform(ch0_waveform),
        .ch0_phase_increment(ch0_phase_increment), .ch0_gain_code(ch0_gain_code),
        .ch1_enable(ch1_enable), .ch1_waveform(ch1_waveform),
        .ch1_phase_increment(ch1_phase_increment), .ch1_gain_code(ch1_gain_code),
        .ch2_enable(ch2_enable), .ch2_waveform(ch2_waveform),
        .ch2_phase_increment(ch2_phase_increment), .ch2_gain_code(ch2_gain_code),
        .data(data)
    );

    always #2.5 clk = ~clk; // 200 MHz

    task apply_config;
        begin
            @(posedge clk);
            config_load <= 1'b1;
            @(posedge clk);
            config_load <= 1'b0;
        end
    endtask

    initial begin
        ch0_enable = 0; ch0_waveform = 0; ch0_phase_increment = 0; ch0_gain_code = 0;
        ch1_enable = 0; ch1_waveform = 0; ch1_phase_increment = 0; ch1_gain_code = 0;
        ch2_enable = 0; ch2_waveform = 0; ch2_phase_increment = 0; ch2_gain_code = 0;

        repeat (4) @(posedge clk);
        rst_n <= 1'b1;

        // Test 1: two equal-phase square waves, gains +1000 and -500.
        // Expected net contribution is approximately +/-500 DAC codes.
        ch0_enable = 1; ch0_waveform = 2'd1;
        ch0_phase_increment = 48'h8000_0000_0000;
        ch0_gain_code = 18'sd1000;
        ch1_enable = 1; ch1_waveform = 2'd1;
        ch1_phase_increment = 48'h8000_0000_0000;
        ch1_gain_code = -18'sd500;
        ch2_enable = 0;
        apply_config();

        repeat (10) @(posedge clk);
        minimum = 65535;
        maximum = 0;
        for (i=0; i<20; i=i+1) begin
            @(posedge clk);
            if (data < minimum) minimum = data;
            if (data > maximum) maximum = data;
        end
        if (minimum < 32255 || minimum > 32280 ||
            maximum < 33255 || maximum > 33280) begin
            $display("FAIL: two-wave signed sum range min=%0d max=%0d", minimum, maximum);
            $finish;
        end
        $display("PASS: two-wave signed superposition min=%0d max=%0d", minimum, maximum);

        // Test 2: three large equal-phase square components must saturate at
        // both ends instead of wrapping around.
        ch0_gain_code = 18'sd100000;
        ch1_gain_code = 18'sd100000;
        ch2_enable = 1; ch2_waveform = 2'd1;
        ch2_phase_increment = 48'h8000_0000_0000;
        ch2_gain_code = 18'sd100000;
        apply_config();

        repeat (10) @(posedge clk);
        saw_zero = 0;
        saw_full = 0;
        for (i=0; i<20; i=i+1) begin
            @(posedge clk);
            if (data == 16'h0000) saw_zero = 1;
            if (data == 16'hffff) saw_full = 1;
        end
        if (!saw_zero || !saw_full) begin
            $display("FAIL: saturation test zero=%0d full=%0d", saw_zero, saw_full);
            $finish;
        end
        $display("PASS: three-wave saturation protects the DAC range.");
        $finish;
    end
endmodule
