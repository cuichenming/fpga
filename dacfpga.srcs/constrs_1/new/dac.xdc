# ACX720-V3 200T board input clock.
create_clock -period 20.000 -name sys_clk [get_ports clk50mhz]
set_property -dict {PACKAGE_PIN Y18 IOSTANDARD LVCMOS33} [get_ports clk50mhz]

# LT7689 serial screen, 115200 baud, 8-N-1.
# Reuse the exposed camera-header row marked "J2  J1" in the photograph.
# Left J2: FPGA TX -> LT7689 RX. Right J1: FPGA RX <- LT7689 TX.
# Both are 3.3 V LVCMOS. Connect screen and FPGA grounds together.
set_property -dict {PACKAGE_PIN J2 IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 4} [get_ports uart_tx]
set_property -dict {PACKAGE_PIN J1 IOSTANDARD LVCMOS33} [get_ports uart_rx]
set_false_path -from [get_ports uart_rx]

# K230 vision-result UART, 115200 baud, 8-N-1.
# K230 UART1_TXD is connected to FPGA package pin B1.
# Keep the K230 and FPGA grounds connected; input standard is 3.3 V LVCMOS.
set_property -dict {PACKAGE_PIN B1 IOSTANDARD LVCMOS33} [get_ports k230_uart_rx]
set_false_path -from [get_ports k230_uart_rx]

# Single-DA adapter on P7.
# Board labels: C1 is the DAC sampling clock and D0..D15 are DAC data.
set_property -dict {PACKAGE_PIN A14 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 8} [get_ports dac_clk]
create_generated_clock -name dac_sample_clk -source [get_pins u_dac_clk/C] \
    -edges {2 3 4} [get_ports dac_clk]

set_property -dict {PACKAGE_PIN A13 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 8} [get_ports {dac_data[0]}]
set_property -dict {PACKAGE_PIN A16 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 8} [get_ports {dac_data[1]}]
set_property -dict {PACKAGE_PIN A15 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 8} [get_ports {dac_data[2]}]
set_property -dict {PACKAGE_PIN A19 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 8} [get_ports {dac_data[3]}]
set_property -dict {PACKAGE_PIN A18 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 8} [get_ports {dac_data[4]}]
set_property -dict {PACKAGE_PIN F14 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 8} [get_ports {dac_data[5]}]
set_property -dict {PACKAGE_PIN F13 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 8} [get_ports {dac_data[6]}]
set_property -dict {PACKAGE_PIN E14 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 8} [get_ports {dac_data[7]}]
set_property -dict {PACKAGE_PIN E13 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 8} [get_ports {dac_data[8]}]
set_property -dict {PACKAGE_PIN B13 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 8} [get_ports {dac_data[9]}]
set_property -dict {PACKAGE_PIN C13 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 8} [get_ports {dac_data[10]}]
set_property -dict {PACKAGE_PIN D15 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 8} [get_ports {dac_data[11]}]
set_property -dict {PACKAGE_PIN D14 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 8} [get_ports {dac_data[12]}]
set_property -dict {PACKAGE_PIN C15 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 8} [get_ports {dac_data[13]}]
set_property -dict {PACKAGE_PIN C14 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 8} [get_ports {dac_data[14]}]
set_property -dict {PACKAGE_PIN B16 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 8} [get_ports {dac_data[15]}]

# MAX5885-compatible timing: data launches on clk_dac rising edge and is
# sampled by the adapter on the forwarded clock rising edge 2.5 ns later.
set_output_delay -clock dac_sample_clk -max 2.10 [get_ports {dac_data[*]}]
set_output_delay -clock dac_sample_clk -min -1.25 [get_ports {dac_data[*]}]
