`timescale 1ns / 1ps

// LT7689 UI serial interface: 115200 baud, 8-N-1, 5A A5 framing,
// CRC16-Modbus.  It publishes the FPGA's default waveform and accepts the
// UI project's mode/output/reset button return values.
module lt7689_uart_ui #(
    parameter integer DEFAULT_AMPLITUDE_MVPP = 500,
    parameter integer AMPLITUDE_MIN_MVPP     = 100,
    parameter integer AMPLITUDE_MAX_MVPP     = 800,
    parameter integer AMPLITUDE_STEP_MVPP    = 100
) (
    input  wire clk,
    input  wire rst_n,
    input  wire uart_rx,
    output wire uart_tx,
    output reg  output_enable,
    output reg [1:0] waveform_select,
    output reg [47:0] phase_increment,
    output reg [15:0] amplitude_mvpp,
    output reg [1:0] mix_preset
);
    localparam integer BAUD_DIV = 434;
    reg [2:0] mode;
    reg [31:0] frequency_centihz;
    reg [39:0] frequency_bcd;
    reg [19:0] amplitude_bcd;
    reg [19:0] sweep_bcd;
    reg [1:0] step_select;
    reg [1:0] selected_field;
    reg [31:0] input_value;
    reg [39:0] input_bcd;
    reg [2:0] input_fraction_digits;
    reg input_has_decimal;
    reg [3:0] input_length;
    reg [22:0] refresh_timer;
    wire [31:0] entered_centihz =
        (input_fraction_digits == 0) ? input_value * 100 :
        (input_fraction_digits == 1) ? input_value * 10 : input_value;
    // The screen amplitude edit field is expressed in Vpp.  Convert its
    // fixed-point keyboard value to integer mVpp: 0.5 -> 500, 0.8 -> 800.
    wire [31:0] entered_mvpp =
        (input_fraction_digits == 0) ? input_value * 32'd1000 :
        (input_fraction_digits == 1) ? input_value * 32'd100 :
        (input_fraction_digits == 2) ? input_value * 32'd10 :
                                       input_value;
    wire [63:0] entered_phase_product = entered_centihz * 16'd56295;
    wire [47:0] entered_phase = (entered_phase_product + 2) >> 2;
    reg refresh;
    reg [23:0] boot_wait;

    wire rx_valid;
    wire [7:0] rx_data;
    uart_rx_8n1 #(.DIVISOR(BAUD_DIV)) u_rx (
        .clk(clk), .rst_n(rst_n), .rx(uart_rx),
        .data(rx_data), .valid(rx_valid)
    );

    reg [8:0] rx_pos;
    reg [8:0] rx_total;
    reg [7:0] rx_cmd;
    reg [15:0] rx_addr;
    reg [15:0] rx_value;

    function [39:0] bcd_adjust;
        input [39:0] value;
        input [3:0] start_digit;
        input add_not_sub;
        integer k;
        reg carry;
        reg [3:0] digit;
        begin
            bcd_adjust = value;
            carry = 1'b1;
            for (k=0; k<10; k=k+1) begin
                if ((k >= start_digit) && carry) begin
                    digit = bcd_adjust[k*4 +: 4];
                    if (add_not_sub) begin
                        if (digit == 9) bcd_adjust[k*4 +: 4] = 0;
                        else begin bcd_adjust[k*4 +: 4] = digit + 1'b1; carry = 0; end
                    end else begin
                        if (digit == 0) bcd_adjust[k*4 +: 4] = 9;
                        else begin bcd_adjust[k*4 +: 4] = digit - 1'b1; carry = 0; end
                    end
                end
            end
        end
    endfunction

    // Exact five-digit BCD conversion for the displayed amplitude value.
    // Shift/add-3 avoids the long cascaded /10 and %10 combinational path.
    function [19:0] bin_to_bcd5;
        // The configured amplitude range is 0..800 mVpp, so ten binary bits
        // are sufficient.  Limiting the converter to those ten bits removes
        // six unnecessary add/shift levels from every UI update path.
        input [9:0] value;
        integer bit_index;
        integer digit_index;
        reg [29:0] shift_reg;
        begin
            shift_reg = {20'd0, value};
            for (bit_index = 0; bit_index < 10; bit_index = bit_index + 1) begin
                for (digit_index = 0; digit_index < 5; digit_index = digit_index + 1) begin
                    if (shift_reg[10 + digit_index*4 +: 4] >= 5)
                        shift_reg[10 + digit_index*4 +: 4] =
                            shift_reg[10 + digit_index*4 +: 4] + 4'd3;
                end
                shift_reg = shift_reg << 1;
            end
            bin_to_bcd5 = shift_reg[29:10];
        end
    endfunction

    always @(posedge clk) begin
        if (!rst_n) begin
            rx_pos <= 0; rx_total <= 0; rx_cmd <= 0;
            rx_addr <= 0; rx_value <= 0;
            mode <= 0; output_enable <= 1'b1;
            waveform_select <= 2'd3;
            frequency_centihz <= 32'd100_000_000;
            amplitude_mvpp <= DEFAULT_AMPLITUDE_MVPP;
            frequency_bcd <= 40'h0100000000;
            amplitude_bcd <= bin_to_bcd5(DEFAULT_AMPLITUDE_MVPP);
            sweep_bcd <= 20'h00000;
            phase_increment <= 48'd1_407_374_883_553;
            mix_preset <= 2'd0;
            step_select <= 2'd1;
            selected_field <= 0; input_value <= 0;
            input_bcd <= 0;
            input_fraction_digits <= 0; input_has_decimal <= 0;
            input_length <= 0;
            refresh_timer <= 0;
            refresh <= 1'b0; boot_wait <= 0;
        end else begin
            refresh <= 1'b0;
            if (refresh_timer == 23'd4_999_999) begin
                refresh_timer <= 0;
                refresh <= 1'b1;
            end else
                refresh_timer <= refresh_timer + 1'b1;
            if (boot_wait < 24'd10_000_000)
                boot_wait <= boot_wait + 1'b1;
            else if (boot_wait == 24'd10_000_000) begin
                boot_wait <= boot_wait + 1'b1;
                refresh <= 1'b1;
            end

            if (rx_valid) begin
                if (rx_pos == 0) begin
                    if (rx_data == 8'h5a) rx_pos <= 1;
                end else if (rx_pos == 1) begin
                    if (rx_data == 8'ha5) rx_pos <= 2;
                    else rx_pos <= (rx_data == 8'h5a) ? 1 : 0;
                end else begin
                    rx_pos <= rx_pos + 1'b1;
                    if (rx_pos == 2) rx_total <= rx_data + 3;
                    if (rx_pos == 3) rx_cmd <= rx_data;
                    if (rx_pos == 4) rx_addr[15:8] <= rx_data;
                    if (rx_pos == 5) rx_addr[7:0] <= rx_data;
                    if (rx_pos == 6) rx_value[15:8] <= rx_data;
                    if (rx_pos == 7) rx_value[7:0] <= rx_data;
                    if ((rx_total != 0) && (rx_pos + 1'b1 == rx_total)) begin
                        rx_pos <= 0;
                        if ((rx_cmd == 8'h41) && (rx_addr == 16'hffff)) begin
                            case (rx_value)
                                16'h1001: begin mode <= 0; refresh <= 1'b1; end
                                16'h1002: begin mode <= 1; refresh <= 1'b1; end
                                16'h1003: begin mode <= 2; refresh <= 1'b1; end
                                16'h1004: begin mode <= 3; refresh <= 1'b1; end
                                16'h1005: begin mode <= 4; refresh <= 1'b1; end
                                16'h1101: begin output_enable <= 1'b1; refresh <= 1'b1; end
                                16'h1100: begin output_enable <= 1'b0; refresh <= 1'b1; end
                                16'h1200: begin
                                    mode <= 0; output_enable <= 1'b0;
                                    waveform_select <= 2'd3;
                                    frequency_centihz <= 32'd100_000_000;
                                    amplitude_mvpp <= DEFAULT_AMPLITUDE_MVPP;
                                    frequency_bcd <= 40'h0100000000;
                                    amplitude_bcd <= bin_to_bcd5(DEFAULT_AMPLITUDE_MVPP);
                                    sweep_bcd <= 20'h00000;
                                    phase_increment <= 48'd1_407_374_883_553;
                                    mix_preset <= 2'd0;
                                    step_select <= 2'd1; refresh <= 1'b1;
                                end
                                16'h1300: begin
                                    mix_preset <= 2'd0;
                                    waveform_select <= waveform_select + 1'b1;
                                    if ((waveform_select == 0) &&
                                        (frequency_centihz > 32'd400_000_000)) begin
                                        frequency_centihz <= 32'd400_000_000;
                                        frequency_bcd <= 40'h0400000000;
                                        phase_increment <= 48'd5_629_499_534_213;
                                    end
                                    refresh <= 1'b1;
                                end
                                16'h1310: begin
                                    mix_preset <= 2'd0;
                                    case (step_select)
                                      0: if (frequency_centihz > 1) begin frequency_centihz <= frequency_centihz-1; frequency_bcd<=bcd_adjust(frequency_bcd,0,0); phase_increment <= phase_increment-48'd14074; end
                                      1: if (frequency_centihz > 1000) begin frequency_centihz <= frequency_centihz-1000; frequency_bcd<=bcd_adjust(frequency_bcd,3,0); phase_increment <= phase_increment-48'd14_073_749; end
                                      2: if (frequency_centihz > 100000) begin frequency_centihz <= frequency_centihz-100000; frequency_bcd<=bcd_adjust(frequency_bcd,5,0); phase_increment <= phase_increment-48'd1_407_374_884; end
                                      3: if (frequency_centihz > 10000000) begin frequency_centihz <= frequency_centihz-10000000; frequency_bcd<=bcd_adjust(frequency_bcd,7,0); phase_increment <= phase_increment-48'd140_737_488_355; end
                                    endcase
                                    refresh <= 1'b1;
                                end
                                16'h1311: begin
                                    mix_preset <= 2'd0;
                                    case (step_select)
                                      0: if (frequency_centihz < ((waveform_select==0)?32'd2_000_000_000:32'd400_000_000)) begin frequency_centihz <= frequency_centihz+1; frequency_bcd<=bcd_adjust(frequency_bcd,0,1); phase_increment <= phase_increment+48'd14074; end
                                      1: if (frequency_centihz <= ((waveform_select==0)?32'd1_999_999_000:32'd399_999_000)) begin frequency_centihz <= frequency_centihz+1000; frequency_bcd<=bcd_adjust(frequency_bcd,3,1); phase_increment <= phase_increment+48'd14_073_749; end
                                      2: if (frequency_centihz <= ((waveform_select==0)?32'd1_999_900_000:32'd399_900_000)) begin frequency_centihz <= frequency_centihz+100000; frequency_bcd<=bcd_adjust(frequency_bcd,5,1); phase_increment <= phase_increment+48'd1_407_374_884; end
                                      3: if (frequency_centihz <= ((waveform_select==0)?32'd1_990_000_000:32'd390_000_000)) begin frequency_centihz <= frequency_centihz+10000000; frequency_bcd<=bcd_adjust(frequency_bcd,7,1); phase_increment <= phase_increment+48'd140_737_488_355; end
                                    endcase
                                    refresh <= 1'b1;
                                end
                                16'h1320: begin
                                    mix_preset <= 2'd0;
                                    if (amplitude_mvpp >= AMPLITUDE_MIN_MVPP + AMPLITUDE_STEP_MVPP) begin
                                        amplitude_mvpp <= amplitude_mvpp - AMPLITUDE_STEP_MVPP;
                                        amplitude_bcd <= bin_to_bcd5(amplitude_mvpp - AMPLITUDE_STEP_MVPP);
                                    end
                                    refresh <= 1'b1;
                                end
                                16'h1321: begin
                                    mix_preset <= 2'd0;
                                    if (amplitude_mvpp + AMPLITUDE_STEP_MVPP <= AMPLITUDE_MAX_MVPP) begin
                                        amplitude_mvpp <= amplitude_mvpp + AMPLITUDE_STEP_MVPP;
                                        amplitude_bcd <= bin_to_bcd5(amplitude_mvpp + AMPLITUDE_STEP_MVPP);
                                    end
                                    refresh <= 1'b1;
                                end
                                16'h1330: begin step_select <= step_select+1'b1; refresh <= 1'b1; end
                                16'h2001: begin mix_preset<=0; waveform_select<=0; refresh<=1; end
                                16'h2002: begin mix_preset<=0; waveform_select<=1; if(frequency_centihz>32'd400_000_000) begin frequency_centihz<=32'd400_000_000;frequency_bcd<=40'h0400000000;phase_increment<=48'd5_629_499_534_213;end refresh<=1; end
                                16'h2003: begin mix_preset<=0; waveform_select<=2; if(frequency_centihz>32'd400_000_000) begin frequency_centihz<=32'd400_000_000;frequency_bcd<=40'h0400000000;phase_increment<=48'd5_629_499_534_213;end refresh<=1; end
                                16'h2004: begin mix_preset<=0; waveform_select<=3; if(frequency_centihz>32'd400_000_000) begin frequency_centihz<=32'd400_000_000;frequency_bcd<=40'h0400000000;phase_increment<=48'd5_629_499_534_213;end refresh<=1; end
                                16'h2101,16'h2102,16'h2103,16'h2104: begin
                                    selected_field <= rx_value[1:0]-1'b1;
                                    input_value<=0; input_fraction_digits<=0;
                                    input_bcd<=0;
                                    input_has_decimal<=0; input_length<=0; refresh<=1;
                                end
                                16'h2201: begin
                                    mix_preset <= 2'd0;
                                    if (selected_field == 2'd1) begin
                                        if (amplitude_mvpp >= AMPLITUDE_MIN_MVPP +
                                                               AMPLITUDE_STEP_MVPP) begin
                                            amplitude_mvpp <= amplitude_mvpp -
                                                              AMPLITUDE_STEP_MVPP;
                                            amplitude_bcd <= bin_to_bcd5(
                                                amplitude_mvpp - AMPLITUDE_STEP_MVPP);
                                        end
                                    end else begin
                                        case(step_select)
                                          0: if(frequency_centihz>1) begin frequency_centihz<=frequency_centihz-1;frequency_bcd<=bcd_adjust(frequency_bcd,0,0);phase_increment<=phase_increment-48'd14074;end
                                          1: if(frequency_centihz>1000) begin frequency_centihz<=frequency_centihz-1000;frequency_bcd<=bcd_adjust(frequency_bcd,3,0);phase_increment<=phase_increment-48'd14_073_749;end
                                          2: if(frequency_centihz>100000) begin frequency_centihz<=frequency_centihz-100000;frequency_bcd<=bcd_adjust(frequency_bcd,5,0);phase_increment<=phase_increment-48'd1_407_374_884;end
                                          3: if(frequency_centihz>10000000) begin frequency_centihz<=frequency_centihz-10000000;frequency_bcd<=bcd_adjust(frequency_bcd,7,0);phase_increment<=phase_increment-48'd140_737_488_355;end
                                        endcase
                                    end
                                    refresh<=1;
                                end
                                16'h2202: begin
                                    mix_preset <= 2'd0;
                                    if (selected_field == 2'd1) begin
                                        if (amplitude_mvpp + AMPLITUDE_STEP_MVPP <=
                                            AMPLITUDE_MAX_MVPP) begin
                                            amplitude_mvpp <= amplitude_mvpp +
                                                              AMPLITUDE_STEP_MVPP;
                                            amplitude_bcd <= bin_to_bcd5(
                                                amplitude_mvpp + AMPLITUDE_STEP_MVPP);
                                        end
                                    end else begin
                                        case(step_select)
                                          0: if(frequency_centihz<((waveform_select==0)?32'd2_000_000_000:32'd400_000_000)) begin frequency_centihz<=frequency_centihz+1;frequency_bcd<=bcd_adjust(frequency_bcd,0,1);phase_increment<=phase_increment+48'd14074;end
                                          1: if(frequency_centihz<=((waveform_select==0)?32'd1_999_999_000:32'd399_999_000)) begin frequency_centihz<=frequency_centihz+1000;frequency_bcd<=bcd_adjust(frequency_bcd,3,1);phase_increment<=phase_increment+48'd14_073_749;end
                                          2: if(frequency_centihz<=((waveform_select==0)?32'd1_999_900_000:32'd399_900_000)) begin frequency_centihz<=frequency_centihz+100000;frequency_bcd<=bcd_adjust(frequency_bcd,5,1);phase_increment<=phase_increment+48'd1_407_374_884;end
                                          3: if(frequency_centihz<=((waveform_select==0)?32'd1_990_000_000:32'd390_000_000)) begin frequency_centihz<=frequency_centihz+10000000;frequency_bcd<=bcd_adjust(frequency_bcd,7,1);phase_increment<=phase_increment+48'd140_737_488_355;end
                                        endcase
                                    end
                                    refresh<=1;
                                end
                                16'h2301: begin
                                    mix_preset <= 2'd0;
                                    if (input_length != 0) begin
                                        if(selected_field==0 &&
                                          entered_centihz>=1 &&
                                          entered_centihz<=((waveform_select==0)?32'd2_000_000_000:32'd400_000_000)) begin
                                            frequency_centihz<=entered_centihz;
                                            frequency_bcd <= (input_fraction_digits==0) ? (input_bcd<<8) :
                                                             (input_fraction_digits==1) ? (input_bcd<<4) :
                                                             (input_fraction_digits==2) ? input_bcd : (input_bcd>>4);
                                            phase_increment<=entered_phase;
                                        end else if(selected_field==1 &&
                                                    entered_mvpp>=AMPLITUDE_MIN_MVPP &&
                                                    entered_mvpp<=AMPLITUDE_MAX_MVPP) begin
                                            amplitude_mvpp<=entered_mvpp[15:0];
                                            amplitude_bcd<=bin_to_bcd5(entered_mvpp[15:0]);
                                        end else if(selected_field==2 && entered_centihz>=1) begin
                                            if(entered_centihz<1000) step_select<=0;
                                            else if(entered_centihz<100000) step_select<=1;
                                            else if(entered_centihz<10000000) step_select<=2;
                                            else step_select<=3;
                                        end else if(selected_field==3 && entered_centihz<=10000) begin
                                            sweep_bcd <= (input_fraction_digits==0) ? (input_bcd<<8) :
                                                         (input_fraction_digits==1) ? (input_bcd<<4) :
                                                         (input_fraction_digits==2) ? input_bcd : (input_bcd>>4);
                                        end
                                        input_value<=0; input_bcd<=0; input_fraction_digits<=0;
                                        input_has_decimal<=0; input_length<=0;
                                    end
                                    refresh<=1;
                                end
                                16'h2302: begin output_enable<=1;refresh<=1;end
                                16'h2303: begin output_enable<=0;refresh<=1;end
                                16'h2304: begin
                                    mix_preset<=0;
                                    waveform_select<=3; frequency_centihz<=32'd100_000_000;
                                    frequency_bcd<=40'h0100000000;
                                    amplitude_mvpp<=DEFAULT_AMPLITUDE_MVPP;
                                    amplitude_bcd<=bin_to_bcd5(DEFAULT_AMPLITUDE_MVPP);
                                    phase_increment<=48'd1_407_374_883_553;
                                    sweep_bcd<=20'h00000;
                                    step_select<=1; input_value<=0;
                                    input_bcd<=0;
                                    input_fraction_digits<=0;input_has_decimal<=0;input_length<=0;refresh<=1;
                                end
                                // Multiple-waveform preset selection.  These values can be
                                // assigned to four LT7689 buttons or sent by the future
                                // image-recognition processor through the same command path.
                                16'h2400: begin mix_preset<=2'd0; refresh<=1; end
                                16'h2401: begin mix_preset<=2'd1; output_enable<=1; refresh<=1; end
                                16'h2402: begin mix_preset<=2'd2; output_enable<=1; refresh<=1; end
                                16'h2403: begin mix_preset<=2'd3; output_enable<=1; refresh<=1; end
                                16'h23ff: refresh<=1;
                                16'h3000,16'h3001,16'h3002,16'h3003,16'h3004,
                                16'h3005,16'h3006,16'h3007,16'h3008,16'h3009: begin
                                    if(input_length<9 && (!input_has_decimal || input_fraction_digits<3)) begin
                                        input_value<=input_value*10+rx_value[3:0];
                                        input_bcd<={input_bcd[35:0],rx_value[3:0]};
                                        input_length<=input_length+1'b1;
                                        if(input_has_decimal) input_fraction_digits<=input_fraction_digits+1'b1;
                                    end refresh<=1;
                                end
                                16'h300a: begin if(!input_has_decimal) input_has_decimal<=1; refresh<=1; end
                                16'h300b: begin
                                    if(input_length!=0) begin input_value<=input_value/10;input_bcd<=input_bcd>>4;input_length<=input_length-1'b1;if(input_fraction_digits!=0)input_fraction_digits<=input_fraction_digits-1'b1;end
                                    refresh<=1;
                                end
                                16'h300c: begin input_value<=0;input_bcd<=0;input_fraction_digits<=0;input_has_decimal<=0;input_length<=0;refresh<=1;end
                                16'h300d: begin
                                    mix_preset<=2'd0;
                                    if(selected_field==0 &&
                                      entered_centihz>=1 &&
                                      entered_centihz<=((waveform_select==0)?32'd2_000_000_000:32'd400_000_000)) begin
                                        frequency_centihz<=entered_centihz;
                                        frequency_bcd <= (input_fraction_digits==0) ? (input_bcd<<8) :
                                                         (input_fraction_digits==1) ? (input_bcd<<4) :
                                                         (input_fraction_digits==2) ? input_bcd : (input_bcd>>4);
                                        phase_increment<=entered_phase;
                                    end else if(selected_field==1 &&
                                                entered_mvpp>=AMPLITUDE_MIN_MVPP &&
                                                entered_mvpp<=AMPLITUDE_MAX_MVPP) begin
                                        amplitude_mvpp<=entered_mvpp[15:0];
                                        amplitude_bcd<=bin_to_bcd5(entered_mvpp[15:0]);
                                    end else if(selected_field==2 && entered_centihz>=1) begin
                                        if(entered_centihz<1000) step_select<=0;
                                        else if(entered_centihz<100000) step_select<=1;
                                        else if(entered_centihz<10000000) step_select<=2;
                                        else step_select<=3;
                                    end else if(selected_field==3 && entered_centihz<=10000) begin
                                        sweep_bcd <= (input_fraction_digits==0) ? (input_bcd<<8) :
                                                     (input_fraction_digits==1) ? (input_bcd<<4) :
                                                     (input_fraction_digits==2) ? input_bcd : (input_bcd>>4);
                                    end
                                    input_value<=0;input_bcd<=0;input_fraction_digits<=0;input_has_decimal<=0;input_length<=0;refresh<=1;
                                end
                                16'h300e: begin
                                    if(input_length<8) begin input_value<=input_value*100;input_bcd<={input_bcd[31:0],8'h00};input_length<=input_length+2;if(input_has_decimal)input_fraction_digits<=input_fraction_digits+2;end
                                    refresh<=1;
                                end
                                default: ;
                            endcase
                        end
                    end
                end
            end
        end
    end

    reg tx_start;
    reg [7:0] tx_byte;
    wire tx_busy;
    uart_tx_8n1 #(.DIVISOR(BAUD_DIV)) u_tx (
        .clk(clk), .rst_n(rst_n), .start(tx_start), .data(tx_byte),
        .tx(uart_tx), .busy(tx_busy)
    );

    localparam S_IDLE=0, S_H0=1, S_H1=2, S_LEN=3, S_CMD=4,
               S_AH=5, S_AL=6, S_DATA=7, S_CL=8, S_CH=9;
    reg [3:0] state;
    reg [3:0] item;
    reg [7:0] data_index;
    reg [15:0] crc;

    function [15:0] crc_next;
        input [15:0] c;
        input [7:0] d;
        integer k;
        reg [15:0] v;
        begin
            v = c ^ d;
            for (k=0; k<8; k=k+1)
                v = v[0] ? ((v >> 1) ^ 16'ha001) : (v >> 1);
            crc_next = v;
        end
    endfunction

    function [15:0] item_addr;
        input [3:0] n;
        begin
            case(n)
                0:item_addr=16'h2000; 1:item_addr=16'h2080;
                2:item_addr=16'h2090; 3:item_addr=16'h20a0;
                4:item_addr=16'h20b0; 5:item_addr=16'h20c0;
                6:item_addr=16'h20d0; 7:item_addr=16'h2020;
                8:item_addr=16'h2030; 9:item_addr=16'h2040;
                10:item_addr=16'h2200; 11:item_addr=16'h2140;
                12:item_addr=16'h2300; default:item_addr=16'h2320;
            endcase
        end
    endfunction

    function [7:0] item_size;
        input [3:0] n;
        begin
            case(n)
                0,1,2:item_size=24; 3,4,5:item_size=20;
                6:item_size=96; 7,8:item_size=16;
                9:item_size=64; 10:item_size=2; 11:item_size=20;
                12:item_size=24; default:item_size=32;
            endcase
        end
    endfunction

    function [7:0] ascii_at;
        input [3:0] n;
        input [7:0] p;
        input [2:0] m;
        input en;
        input [1:0] wave;
        input [39:0] freq;
        input [19:0] amp;
        input [19:0] sweep;
        input [1:0] step;
        input [1:0] field;
        input [39:0] edit_bcd;
        input [3:0] edit_length;
        input edit_has_decimal;
        input [2:0] edit_fraction_digits;
        integer digit_pos;
        integer decimal_pos;
        integer bcd_shift;
        begin
            ascii_at = 0;
            case(n)
                0: case(m)
                    0: case(p) 0:ascii_at="K";1:ascii_at="E";2:ascii_at="Y";3:ascii_at="B";4:ascii_at="O";5:ascii_at="A";6:ascii_at="R";7:ascii_at="D";default:;endcase
                    1: case(p) 0:ascii_at="S";1:ascii_at="H";2:ascii_at="A";3:ascii_at="P";4:ascii_at="E";default:;endcase
                    2: case(p) 0:ascii_at="Q";1:ascii_at="R";default:;endcase
                    3: case(p) 0:ascii_at="T";1:ascii_at="E";2:ascii_at="X";3:ascii_at="T";default:;endcase
                    default: case(p) 0:ascii_at="G";1:ascii_at="E";2:ascii_at="S";3:ascii_at="T";4:ascii_at="U";5:ascii_at="R";6:ascii_at="E";default:;endcase
                   endcase
                1: case(wave)
                    0: case(p) 0:ascii_at="S";1:ascii_at="I";2:ascii_at="N";3:ascii_at="E";default:;endcase
                    1: case(p) 0:ascii_at="S";1:ascii_at="Q";2:ascii_at="U";3:ascii_at="A";4:ascii_at="R";5:ascii_at="E";default:;endcase
                    2: case(p) 0:ascii_at="T";1:ascii_at="R";2:ascii_at="I";3:ascii_at="A";4:ascii_at="N";5:ascii_at="G";6:ascii_at="L";7:ascii_at="E";default:;endcase
                    default: case(p) 0:ascii_at="S";1:ascii_at="A";2:ascii_at="W";3:ascii_at="T";4:ascii_at="O";5:ascii_at="O";6:ascii_at="T";7:ascii_at="H";default:;endcase
                   endcase
                2: case(p)
                    0:ascii_at="0"+freq[39:36]; 1:ascii_at="0"+freq[35:32];
                    2:ascii_at="0"+freq[31:28]; 3:ascii_at="0"+freq[27:24];
                    4:ascii_at="0"+freq[23:20]; 5:ascii_at="0"+freq[19:16];
                    6:ascii_at="0"+freq[15:12]; 7:ascii_at="0"+freq[11:8];
                    8:ascii_at="."; 9:ascii_at="0"+freq[7:4];
                    10:ascii_at="0"+freq[3:0]; 11:ascii_at=" ";
                    12:ascii_at="H";13:ascii_at="z";default:;
                   endcase
                3: case(p)
                    0:ascii_at="0"+amp[19:16];1:ascii_at="0"+amp[15:12];
                    2:ascii_at="0"+amp[11:8];3:ascii_at="0"+amp[7:4];
                    4:ascii_at="0"+amp[3:0];5:ascii_at=" ";6:ascii_at="m";
                    7:ascii_at="V";8:ascii_at="p";9:ascii_at="p";default:;
                   endcase
                4: case(p)
                    0:ascii_at="0"+sweep[19:16];1:ascii_at="0"+sweep[15:12];
                    2:ascii_at="0"+sweep[11:8];3:ascii_at=".";
                    4:ascii_at="0"+sweep[7:4];5:ascii_at="0"+sweep[3:0];
                    6:ascii_at="%";default:;
                   endcase
                11: case(step)
                    0: case(p) 0:ascii_at="0";1:ascii_at=".";2:ascii_at="0";3:ascii_at="1";4:ascii_at="H";5:ascii_at="z";default:;endcase
                    1: case(p) 0:ascii_at="1";1:ascii_at="0";2:ascii_at="H";3:ascii_at="z";default:;endcase
                    2: case(p) 0:ascii_at="1";1:ascii_at="k";2:ascii_at="H";3:ascii_at="z";default:;endcase
                    default: case(p) 0:ascii_at="1";1:ascii_at="0";2:ascii_at="0";3:ascii_at="k";4:ascii_at="H";5:ascii_at="z";default:;endcase
                   endcase
                12: case(field)
                    0: case(p) 0:ascii_at="F";1:ascii_at="R";2:ascii_at="E";3:ascii_at="Q";default:;endcase
                    1: case(p) 0:ascii_at="V";1:ascii_at="P";2:ascii_at="P";default:;endcase
                    2: case(p) 0:ascii_at="S";1:ascii_at="T";2:ascii_at="E";3:ascii_at="P";default:;endcase
                    default: case(p) 0:ascii_at="S";1:ascii_at="W";2:ascii_at="E";3:ascii_at="E";4:ascii_at="P";default:;endcase
                   endcase
                13: begin
                    decimal_pos = edit_length - edit_fraction_digits;
                    if (edit_has_decimal && (p == decimal_pos))
                        ascii_at = ".";
                    else begin
                        digit_pos = p;
                        if (edit_has_decimal && (p > decimal_pos))
                            digit_pos = p - 1;
                        if (digit_pos < edit_length) begin
                            bcd_shift = (edit_length - 1 - digit_pos) * 4;
                            ascii_at = "0" + ((edit_bcd >> bcd_shift) & 4'hf);
                        end
                    end
                   end
                5: if(en) case(p) 0:ascii_at="R";1:ascii_at="U";2:ascii_at="N";3:ascii_at="N";4:ascii_at="I";5:ascii_at="N";6:ascii_at="G";default:;endcase
                   else case(p) 0:ascii_at="S";1:ascii_at="T";2:ascii_at="O";3:ascii_at="P";4:ascii_at="P";5:ascii_at="E";6:ascii_at="D";default:;endcase
                6: case(p) 0:ascii_at="M";1:ascii_at="A";2:ascii_at="N";3:ascii_at="U";4:ascii_at="A";5:ascii_at="L";6:ascii_at=" ";7:ascii_at="D";8:ascii_at="D";9:ascii_at="S";10:ascii_at=" ";11:ascii_at="C";12:ascii_at="O";13:ascii_at="N";14:ascii_at="T";15:ascii_at="R";16:ascii_at="O";17:ascii_at="L";default:;endcase
                7,8: if(p==0) ascii_at="-";
                9: case(p) 0:ascii_at="R";1:ascii_at="E";2:ascii_at="A";3:ascii_at="D";4:ascii_at="Y";default:;endcase
                default: ascii_at=0;
            endcase
        end
    endfunction

    wire [15:0] current_addr = item_addr(item);
    wire [7:0] current_size = item_size(item);

    always @(posedge clk) begin
        if(!rst_n) begin
            state<=S_IDLE; item<=0; data_index<=0; crc<=16'hffff;
            tx_start<=0; tx_byte<=8'hff;
        end else begin
            tx_start<=0;
            if(refresh && state==S_IDLE) begin item<=0; state<=S_H0; end
            if(!tx_busy && !tx_start) begin
                case(state)
                    S_H0: begin tx_byte<=8'h5a;tx_start<=1;state<=S_H1;end
                    S_H1: begin tx_byte<=8'ha5;tx_start<=1;state<=S_LEN;end
                    S_LEN:begin tx_byte<=current_size+5;tx_start<=1;crc<=16'hffff;state<=S_CMD;end
                    S_CMD:begin tx_byte<=8'h10;tx_start<=1;crc<=crc_next(crc,8'h10);state<=S_AH;end
                    S_AH: begin tx_byte<=current_addr[15:8];tx_start<=1;crc<=crc_next(crc,current_addr[15:8]);state<=S_AL;end
                    S_AL: begin tx_byte<=current_addr[7:0];tx_start<=1;crc<=crc_next(crc,current_addr[7:0]);data_index<=0;state<=S_DATA;end
                    S_DATA:begin
                        tx_byte<=ascii_at(item,data_index,mode,output_enable,waveform_select,frequency_bcd,amplitude_bcd,sweep_bcd,step_select,selected_field,input_bcd,input_length,input_has_decimal,input_fraction_digits);
                        tx_start<=1; crc<=crc_next(crc,ascii_at(item,data_index,mode,output_enable,waveform_select,frequency_bcd,amplitude_bcd,sweep_bcd,step_select,selected_field,input_bcd,input_length,input_has_decimal,input_fraction_digits));
                        if(data_index+1==current_size) state<=S_CL;
                        else data_index<=data_index+1'b1;
                    end
                    S_CL:begin tx_byte<=crc[7:0];tx_start<=1;state<=S_CH;end
                    S_CH:begin
                        tx_byte<=crc[15:8];tx_start<=1;
                        if(item==13) state<=S_IDLE;
                        else begin item<=item+1'b1;state<=S_H0;end
                    end
                    default:;
                endcase
            end
        end
    end
endmodule

module uart_tx_8n1 #(parameter integer DIVISOR=434)(
    input wire clk,input wire rst_n,input wire start,input wire [7:0] data,
    output reg tx,output reg busy
);
    reg [15:0] count; reg [3:0] bit_no; reg [9:0] shift;
    always @(posedge clk) begin
        if(!rst_n) begin tx<=1;busy<=0;count<=0;bit_no<=0;shift<=10'h3ff;end
        else if(!busy) begin
            tx<=1;
            if(start) begin shift<={1'b1,data,1'b0};busy<=1;count<=0;bit_no<=0;tx<=0;end
        end else if(count==DIVISOR-1) begin
            count<=0;
            if(bit_no==9) begin busy<=0;tx<=1;end
            else begin bit_no<=bit_no+1'b1;shift<=shift>>1;tx<=shift[1];end
        end else count<=count+1'b1;
    end
endmodule

module uart_rx_8n1 #(parameter integer DIVISOR=434)(
    input wire clk,input wire rst_n,input wire rx,
    output reg [7:0] data,output reg valid
);
    reg r0,r1; reg [15:0] count; reg [3:0] bit_no; reg busy; reg [7:0] shift;
    always @(posedge clk) begin
        r0<=rx;r1<=r0;valid<=0;
        if(!rst_n) begin count<=0;bit_no<=0;busy<=0;data<=0;shift<=0;r0<=1;r1<=1;end
        else if(!busy) begin
            // A low level may be a start bit.  First move to its centre;
            // do not store the start bit as data bit zero.
            if(!r1) begin busy<=1;count<=0;bit_no<=0;end
        end else if(bit_no==0) begin
            if(count==DIVISOR/2-1) begin
                count<=0;
                if(!r1)
                    bit_no<=1;       // confirmed start bit
                else
                    busy<=0;         // reject a short low glitch
            end else count<=count+1'b1;
        end else if(count==DIVISOR-1) begin
            count<=0;
            if(bit_no<=8) begin
                shift[bit_no-1]<=r1; // sample D0 through D7
                bit_no<=bit_no+1'b1;
            end else begin
                busy<=0;             // sample the stop bit
                bit_no<=0;
                if(r1) begin data<=shift;valid<=1;end
            end
        end else count<=count+1'b1;
    end
endmodule
