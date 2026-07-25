`timescale 1ns / 1ps

// Single 16-bit DAC output with up to three internally superposed DDS channels.
// Two independent UART inputs are retained:
//   uart_rx      : LT7689 screen protocol (existing manual control)
//   k230_uart_rx : K230 fixed 48-byte vision protocol
// The most recent valid controller wins.  A new K230 packet selects vision
// control; changing any LT7689 waveform setting selects manual control again.
module dac #(
    parameter integer WAVEFORM                 = 2,
    parameter integer FREQUENCY_CENTIHZ        = 100_000_000,
    parameter integer AMPLITUDE_MVPP           = 500,
    parameter integer MANUAL_FULL_SCALE_MVPP   = 800,
    parameter integer DAC_FULL_SCALE_MVPP      = 10_000
) (
    input  wire        clk50mhz,
    input  wire        uart_rx,
    input  wire        k230_uart_rx,
    output wire        uart_tx,
    output wire        dac_clk,
    output wire [15:0] dac_data
);
    wire clk_dac_mmcm;
    wire clk_fb;
    wire clk_fb_buf;
    wire clk_dac;
    wire mmcm_locked;

    MMCME2_BASE #(
        .BANDWIDTH("OPTIMIZED"),
        .CLKFBOUT_MULT_F(20.000),
        .CLKIN1_PERIOD(20.000),
        .CLKOUT0_DIVIDE_F(5.000),
        .DIVCLK_DIVIDE(1),
        .CLKOUT0_DUTY_CYCLE(0.500),
        .CLKOUT0_PHASE(0.000),
        .STARTUP_WAIT("FALSE")
    ) u_mmcm (
        .CLKIN1(clk50mhz), .RST(1'b0), .PWRDWN(1'b0),
        .CLKFBIN(clk_fb_buf), .CLKFBOUT(clk_fb),
        .CLKOUT0(clk_dac_mmcm), .LOCKED(mmcm_locked),
        .CLKFBOUTB(), .CLKOUT0B(), .CLKOUT1(), .CLKOUT1B(),
        .CLKOUT2(), .CLKOUT2B(), .CLKOUT3(), .CLKOUT3B(),
        .CLKOUT4(), .CLKOUT5(), .CLKOUT6()
    );

    BUFG u_clkfb_buf (.I(clk_fb), .O(clk_fb_buf));
    BUFG u_clkdac_buf (.I(clk_dac_mmcm), .O(clk_dac));

    ODDR #(
        .DDR_CLK_EDGE("SAME_EDGE"),
        .INIT(1'b0),
        .SRTYPE("SYNC")
    ) u_dac_clk (
        .Q(dac_clk), .C(clk_dac), .CE(mmcm_locked),
        .D1(1'b0), .D2(1'b1), .R(1'b0), .S(1'b0)
    );

    // ---------------------------------------------------------------------
    // Existing LT7689 manual-control path.
    // ---------------------------------------------------------------------
    wire ui_output_enable;
    wire [1:0] ui_waveform_select;
    wire [47:0] ui_phase_increment;
    wire [15:0] ui_amplitude_mvpp;
    wire [15:0] ui_peak_code;
    wire [1:0] ui_mix_preset;

    amplitude_code_mapper #(
        .FULL_SCALE_MVPP(MANUAL_FULL_SCALE_MVPP)
    ) u_amplitude_mapper (
        .amplitude_mvpp(ui_amplitude_mvpp),
        .peak_code(ui_peak_code)
    );

    wire manual_output_enable_50;
    wire manual_ch0_enable_50;
    wire [1:0] manual_ch0_waveform_50;
    wire [47:0] manual_ch0_phase_50;
    wire signed [17:0] manual_ch0_gain_50;
    wire manual_ch1_enable_50;
    wire [1:0] manual_ch1_waveform_50;
    wire [47:0] manual_ch1_phase_50;
    wire signed [17:0] manual_ch1_gain_50;
    wire manual_ch2_enable_50;
    wire [1:0] manual_ch2_waveform_50;
    wire [47:0] manual_ch2_phase_50;
    wire signed [17:0] manual_ch2_gain_50;

    waveform_mix_config #(
        .FULL_SCALE_MVPP(DAC_FULL_SCALE_MVPP)
    ) u_mix_config (
        .manual_output_enable(ui_output_enable),
        .manual_waveform(ui_waveform_select),
        .manual_phase_increment(ui_phase_increment),
        .manual_peak_code(ui_peak_code),
        .mix_preset(ui_mix_preset),
        .output_enable(manual_output_enable_50),
        .ch0_enable(manual_ch0_enable_50),
        .ch0_waveform(manual_ch0_waveform_50),
        .ch0_phase_increment(manual_ch0_phase_50),
        .ch0_gain_code(manual_ch0_gain_50),
        .ch1_enable(manual_ch1_enable_50),
        .ch1_waveform(manual_ch1_waveform_50),
        .ch1_phase_increment(manual_ch1_phase_50),
        .ch1_gain_code(manual_ch1_gain_50),
        .ch2_enable(manual_ch2_enable_50),
        .ch2_waveform(manual_ch2_waveform_50),
        .ch2_phase_increment(manual_ch2_phase_50),
        .ch2_gain_code(manual_ch2_gain_50)
    );

    lt7689_uart_ui #(
        .DEFAULT_AMPLITUDE_MVPP(AMPLITUDE_MVPP),
        .AMPLITUDE_MIN_MVPP(100),
        .AMPLITUDE_MAX_MVPP(MANUAL_FULL_SCALE_MVPP),
        .AMPLITUDE_STEP_MVPP(100)
    ) u_lt7689_ui (
        .clk(clk50mhz),
        .rst_n(mmcm_locked),
        .uart_rx(uart_rx),
        .uart_tx(uart_tx),
        .output_enable(ui_output_enable),
        .waveform_select(ui_waveform_select),
        .phase_increment(ui_phase_increment),
        .amplitude_mvpp(ui_amplitude_mvpp),
        .mix_preset(ui_mix_preset)
    );

    // ---------------------------------------------------------------------
    // K230 UART receive, frame parsing and DDS-configuration conversion.
    // ---------------------------------------------------------------------
    wire [7:0] k230_rx_data;
    wire k230_rx_valid;
    wire k230_uart_frame_error;

    k230_uart_rx #(
        .CLK_FREQ_HZ(50_000_000),
        .BAUD_RATE(115_200)
    ) u_k230_uart_rx (
        .clk(clk50mhz),
        .rst_n(mmcm_locked),
        .uart_rx_i(k230_uart_rx),
        .data_o(k230_rx_data),
        .data_valid_o(k230_rx_valid),
        .frame_error_o(k230_uart_frame_error)
    );

    (* MARK_DEBUG="TRUE" *) wire k230_packet_valid;
    (* MARK_DEBUG="TRUE" *) wire k230_crc_error;
    (* MARK_DEBUG="TRUE" *) wire [7:0] k230_packet_type;
    (* MARK_DEBUG="TRUE" *) wire [7:0] k230_sequence;
    (* MARK_DEBUG="TRUE" *) wire [7:0] k230_source;
    (* MARK_DEBUG="TRUE" *) wire [1:0] k230_component_count;
    (* MARK_DEBUG="TRUE" *) wire [7:0] k230_flags;
    wire [7:0] k230_sweep_percent;
    (* MARK_DEBUG="TRUE" *) wire [7:0] k230_action;
    (* MARK_DEBUG="TRUE" *) wire [7:0] k230_formula;
    (* MARK_DEBUG="TRUE" *) wire [7:0] k230_wave1, k230_shape1, k230_color1;
    (* MARK_DEBUG="TRUE" *) wire signed [7:0] k230_coeff1;
    (* MARK_DEBUG="TRUE" *) wire [31:0] k230_frequency1_hz;
    (* MARK_DEBUG="TRUE" *) wire [15:0] k230_amplitude1_mvpp;
    (* MARK_DEBUG="TRUE" *) wire [7:0] k230_wave2, k230_shape2, k230_color2;
    (* MARK_DEBUG="TRUE" *) wire signed [7:0] k230_coeff2;
    (* MARK_DEBUG="TRUE" *) wire [31:0] k230_frequency2_hz;
    (* MARK_DEBUG="TRUE" *) wire [15:0] k230_amplitude2_mvpp;
    (* MARK_DEBUG="TRUE" *) wire [7:0] k230_wave3, k230_shape3, k230_color3;
    (* MARK_DEBUG="TRUE" *) wire signed [7:0] k230_coeff3;
    (* MARK_DEBUG="TRUE" *) wire [31:0] k230_frequency3_hz;
    (* MARK_DEBUG="TRUE" *) wire [15:0] k230_amplitude3_mvpp;

    k230_vision_parser u_k230_parser (
        .clk(clk50mhz),
        .rst_n(mmcm_locked),
        .rx_data_i(k230_rx_data),
        .rx_valid_i(k230_rx_valid),
        .rx_frame_error_i(k230_uart_frame_error),
        .packet_valid_o(k230_packet_valid),
        .crc_error_o(k230_crc_error),
        .packet_type_o(k230_packet_type),
        .sequence_o(k230_sequence),
        .source_o(k230_source),
        .component_count_o(k230_component_count),
        .flags_o(k230_flags),
        .sweep_percent_o(k230_sweep_percent),
        .action_o(k230_action),
        .formula_o(k230_formula),
        .wave1_o(k230_wave1),
        .shape1_o(k230_shape1),
        .color1_o(k230_color1),
        .coeff1_o(k230_coeff1),
        .frequency1_hz_o(k230_frequency1_hz),
        .amplitude1_mvpp_o(k230_amplitude1_mvpp),
        .wave2_o(k230_wave2),
        .shape2_o(k230_shape2),
        .color2_o(k230_color2),
        .coeff2_o(k230_coeff2),
        .frequency2_hz_o(k230_frequency2_hz),
        .amplitude2_mvpp_o(k230_amplitude2_mvpp),
        .wave3_o(k230_wave3),
        .shape3_o(k230_shape3),
        .color3_o(k230_color3),
        .coeff3_o(k230_coeff3),
        .frequency3_hz_o(k230_frequency3_hz),
        .amplitude3_mvpp_o(k230_amplitude3_mvpp)
    );

    (* MARK_DEBUG="TRUE" *) wire k230_config_valid;
    wire k230_output_enable_50;
    wire k230_ch0_enable_50;
    wire [1:0] k230_ch0_waveform_50;
    wire [47:0] k230_ch0_phase_50;
    wire signed [17:0] k230_ch0_gain_50;
    wire k230_ch1_enable_50;
    wire [1:0] k230_ch1_waveform_50;
    wire [47:0] k230_ch1_phase_50;
    wire signed [17:0] k230_ch1_gain_50;
    wire k230_ch2_enable_50;
    wire [1:0] k230_ch2_waveform_50;
    wire [47:0] k230_ch2_phase_50;
    wire signed [17:0] k230_ch2_gain_50;

    k230_waveform_control #(
        .DAC_SAMPLE_RATE_HZ(200_000_000),
        .FULL_SCALE_MVPP(DAC_FULL_SCALE_MVPP)
    ) u_k230_control (
        .clk(clk50mhz),
        .rst_n(mmcm_locked),
        .packet_valid_i(k230_packet_valid),
        .component_count_i(k230_component_count),
        .flags_i(k230_flags),
        .wave1_i(k230_wave1),
        .coeff1_i(k230_coeff1),
        .frequency1_hz_i(k230_frequency1_hz),
        .amplitude1_mvpp_i(k230_amplitude1_mvpp),
        .wave2_i(k230_wave2),
        .coeff2_i(k230_coeff2),
        .frequency2_hz_i(k230_frequency2_hz),
        .amplitude2_mvpp_i(k230_amplitude2_mvpp),
        .wave3_i(k230_wave3),
        .coeff3_i(k230_coeff3),
        .frequency3_hz_i(k230_frequency3_hz),
        .amplitude3_mvpp_i(k230_amplitude3_mvpp),
        .config_valid_o(k230_config_valid),
        .output_enable_o(k230_output_enable_50),
        .ch0_enable_o(k230_ch0_enable_50),
        .ch0_waveform_o(k230_ch0_waveform_50),
        .ch0_phase_increment_o(k230_ch0_phase_50),
        .ch0_gain_code_o(k230_ch0_gain_50),
        .ch1_enable_o(k230_ch1_enable_50),
        .ch1_waveform_o(k230_ch1_waveform_50),
        .ch1_phase_increment_o(k230_ch1_phase_50),
        .ch1_gain_code_o(k230_ch1_gain_50),
        .ch2_enable_o(k230_ch2_enable_50),
        .ch2_waveform_o(k230_ch2_waveform_50),
        .ch2_phase_increment_o(k230_ch2_phase_50),
        .ch2_gain_code_o(k230_ch2_gain_50)
    );

    // Last-writer-wins source selection.  K230 takes control after any valid
    // K230 frame.  The LT7689 takes it back when its actual settings change.
    wire [68:0] manual_control_signature = {
        ui_output_enable,
        ui_waveform_select,
        ui_phase_increment,
        ui_amplitude_mvpp,
        ui_mix_preset
    };
    reg [68:0] manual_control_previous;
    (* MARK_DEBUG="TRUE" *) reg use_k230_control;

    always @(posedge clk50mhz) begin
        if (!mmcm_locked) begin
            manual_control_previous <= manual_control_signature;
            use_k230_control <= 1'b0;
        end else begin
            if (manual_control_signature != manual_control_previous)
                use_k230_control <= 1'b0;
            manual_control_previous <= manual_control_signature;

            if (k230_packet_valid)
                use_k230_control <= k230_flags[1];
        end
    end

    wire cfg_output_enable_50 = use_k230_control ? k230_output_enable_50 : manual_output_enable_50;
    wire cfg_ch0_enable_50 = use_k230_control ? k230_ch0_enable_50 : manual_ch0_enable_50;
    wire [1:0] cfg_ch0_waveform_50 = use_k230_control ? k230_ch0_waveform_50 : manual_ch0_waveform_50;
    wire [47:0] cfg_ch0_phase_50 = use_k230_control ? k230_ch0_phase_50 : manual_ch0_phase_50;
    wire signed [17:0] cfg_ch0_gain_50 = use_k230_control ? k230_ch0_gain_50 : manual_ch0_gain_50;
    wire cfg_ch1_enable_50 = use_k230_control ? k230_ch1_enable_50 : manual_ch1_enable_50;
    wire [1:0] cfg_ch1_waveform_50 = use_k230_control ? k230_ch1_waveform_50 : manual_ch1_waveform_50;
    wire [47:0] cfg_ch1_phase_50 = use_k230_control ? k230_ch1_phase_50 : manual_ch1_phase_50;
    wire signed [17:0] cfg_ch1_gain_50 = use_k230_control ? k230_ch1_gain_50 : manual_ch1_gain_50;
    wire cfg_ch2_enable_50 = use_k230_control ? k230_ch2_enable_50 : manual_ch2_enable_50;
    wire [1:0] cfg_ch2_waveform_50 = use_k230_control ? k230_ch2_waveform_50 : manual_ch2_waveform_50;
    wire [47:0] cfg_ch2_phase_50 = use_k230_control ? k230_ch2_phase_50 : manual_ch2_phase_50;
    wire signed [17:0] cfg_ch2_gain_50 = use_k230_control ? k230_ch2_gain_50 : manual_ch2_gain_50;

    // ---------------------------------------------------------------------
    // Existing 50 MHz -> 200 MHz mailbox and DDS/DAC path.
    // ---------------------------------------------------------------------
    wire [207:0] config_bus_50 = {
        cfg_output_enable_50,
        cfg_ch2_enable_50, cfg_ch2_waveform_50, cfg_ch2_phase_50, cfg_ch2_gain_50,
        cfg_ch1_enable_50, cfg_ch1_waveform_50, cfg_ch1_phase_50, cfg_ch1_gain_50,
        cfg_ch0_enable_50, cfg_ch0_waveform_50, cfg_ch0_phase_50, cfg_ch0_gain_50
    };

    wire [207:0] config_bus_dac;
    wire config_update_dac;
    config_cdc_bus #(.WIDTH(208)) u_config_cdc (
        .src_clk(clk50mhz),
        .src_rst_n(mmcm_locked),
        .src_data(config_bus_50),
        .dst_clk(clk_dac),
        .dst_rst_n(mmcm_locked),
        .dst_data(config_bus_dac),
        .dst_update(config_update_dac)
    );

    wire signed [17:0] cfg_ch0_gain_dac = config_bus_dac[17:0];
    wire [47:0] cfg_ch0_phase_dac = config_bus_dac[65:18];
    wire [1:0] cfg_ch0_waveform_dac = config_bus_dac[67:66];
    wire cfg_ch0_enable_dac = config_bus_dac[68];

    wire signed [17:0] cfg_ch1_gain_dac = config_bus_dac[86:69];
    wire [47:0] cfg_ch1_phase_dac = config_bus_dac[134:87];
    wire [1:0] cfg_ch1_waveform_dac = config_bus_dac[136:135];
    wire cfg_ch1_enable_dac = config_bus_dac[137];

    wire signed [17:0] cfg_ch2_gain_dac = config_bus_dac[155:138];
    wire [47:0] cfg_ch2_phase_dac = config_bus_dac[203:156];
    wire [1:0] cfg_ch2_waveform_dac = config_bus_dac[205:204];
    wire cfg_ch2_enable_dac = config_bus_dac[206];
    wire cfg_output_enable_dac = config_bus_dac[207];

    wire [15:0] mixed_waveform_data;
    multi_waveform_dds u_multi_waveform (
        .clk(clk_dac),
        .rst_n(mmcm_locked),
        .config_load(config_update_dac),
        .ch0_enable(cfg_ch0_enable_dac),
        .ch0_waveform(cfg_ch0_waveform_dac),
        .ch0_phase_increment(cfg_ch0_phase_dac),
        .ch0_gain_code(cfg_ch0_gain_dac),
        .ch1_enable(cfg_ch1_enable_dac),
        .ch1_waveform(cfg_ch1_waveform_dac),
        .ch1_phase_increment(cfg_ch1_phase_dac),
        .ch1_gain_code(cfg_ch1_gain_dac),
        .ch2_enable(cfg_ch2_enable_dac),
        .ch2_waveform(cfg_ch2_waveform_dac),
        .ch2_phase_increment(cfg_ch2_phase_dac),
        .ch2_gain_code(cfg_ch2_gain_dac),
        .data(mixed_waveform_data)
    );

    (* IOB="TRUE", KEEP="TRUE" *) reg [15:0] dac_data_reg = 16'h8000;
    always @(posedge clk_dac) begin
        if (!mmcm_locked)
            dac_data_reg <= 16'h8000;
        else
            dac_data_reg <= cfg_output_enable_dac ? mixed_waveform_data : 16'h8000;
    end
    assign dac_data = dac_data_reg;

endmodule
