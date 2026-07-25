`timescale 1ns / 1ps

module tb_amplitude_code_mapper;
    reg [15:0] amplitude_mvpp;
    wire [15:0] code_raw800;
    wire [15:0] code_final10v;

    amplitude_code_mapper #(.FULL_SCALE_MVPP(800)) u_raw (
        .amplitude_mvpp(amplitude_mvpp), .peak_code(code_raw800)
    );
    amplitude_code_mapper #(.FULL_SCALE_MVPP(10000)) u_final (
        .amplitude_mvpp(amplitude_mvpp), .peak_code(code_final10v)
    );

    task expect_range;
        input [15:0] actual;
        input integer low;
        input integer high;
        input [255:0] name;
        begin
            if (actual < low || actual > high) begin
                $display("FAIL %0s: actual=%0d expected=%0d..%0d", name, actual, low, high);
                $finish;
            end
        end
    endtask

    initial begin
        amplitude_mvpp = 16'd100; #1;
        expect_range(code_raw800, 4095, 4097, "800mV FS, 100mV");
        expect_range(code_final10v, 327, 329, "10V FS, 100mV");

        amplitude_mvpp = 16'd500; #1;
        expect_range(code_raw800, 20478, 20480, "800mV FS, 500mV");
        expect_range(code_final10v, 1637, 1639, "10V FS, 500mV");

        amplitude_mvpp = 16'd800; #1;
        expect_range(code_raw800, 32767, 32767, "800mV FS, 800mV");
        expect_range(code_final10v, 2620, 2622, "10V FS, 800mV");

        amplitude_mvpp = 16'd10000; #1;
        expect_range(code_raw800, 32767, 32767, "800mV FS saturation");
        expect_range(code_final10v, 32767, 32767, "10V FS, 10V");

        $display("PASS: amplitude mapper calibration verified.");
        $finish;
    end
endmodule
