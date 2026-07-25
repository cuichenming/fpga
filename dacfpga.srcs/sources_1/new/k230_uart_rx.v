`timescale 1ns / 1ps

// K230 -> FPGA UART receiver, 115200 baud, 8 data bits, no parity, 1 stop bit.
// The input is synchronized before the receiver samples the middle of each bit.
module k230_uart_rx #(
    parameter integer CLK_FREQ_HZ = 50_000_000,
    parameter integer BAUD_RATE   = 115_200
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       uart_rx_i,
    output reg  [7:0] data_o,
    output reg        data_valid_o,
    output reg        frame_error_o
);
    localparam integer CLKS_PER_BIT = CLK_FREQ_HZ / BAUD_RATE;
    localparam integer HALF_BIT     = CLKS_PER_BIT / 2;
    localparam integer COUNT_WIDTH  = $clog2(CLKS_PER_BIT + 1);

    localparam [2:0] S_IDLE  = 3'd0;
    localparam [2:0] S_START = 3'd1;
    localparam [2:0] S_DATA  = 3'd2;
    localparam [2:0] S_STOP  = 3'd3;

    (* ASYNC_REG="TRUE" *) reg rx_meta;
    (* ASYNC_REG="TRUE" *) reg rx_sync;
    reg [2:0] state;
    reg [COUNT_WIDTH-1:0] clock_count;
    reg [2:0] bit_index;
    reg [7:0] shift_register;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_meta <= 1'b1;
            rx_sync <= 1'b1;
        end else begin
            rx_meta <= uart_rx_i;
            rx_sync <= rx_meta;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state          <= S_IDLE;
            clock_count    <= {COUNT_WIDTH{1'b0}};
            bit_index      <= 3'd0;
            shift_register <= 8'd0;
            data_o         <= 8'd0;
            data_valid_o   <= 1'b0;
            frame_error_o  <= 1'b0;
        end else begin
            data_valid_o  <= 1'b0;
            frame_error_o <= 1'b0;

            case (state)
                S_IDLE: begin
                    clock_count <= {COUNT_WIDTH{1'b0}};
                    bit_index   <= 3'd0;
                    if (!rx_sync)
                        state <= S_START;
                end

                S_START: begin
                    if (clock_count == HALF_BIT - 1) begin
                        clock_count <= {COUNT_WIDTH{1'b0}};
                        if (!rx_sync)
                            state <= S_DATA;
                        else
                            state <= S_IDLE;
                    end else begin
                        clock_count <= clock_count + 1'b1;
                    end
                end

                S_DATA: begin
                    if (clock_count == CLKS_PER_BIT - 1) begin
                        clock_count <= {COUNT_WIDTH{1'b0}};
                        shift_register[bit_index] <= rx_sync;
                        if (bit_index == 3'd7) begin
                            bit_index <= 3'd0;
                            state <= S_STOP;
                        end else begin
                            bit_index <= bit_index + 1'b1;
                        end
                    end else begin
                        clock_count <= clock_count + 1'b1;
                    end
                end

                S_STOP: begin
                    if (clock_count == CLKS_PER_BIT - 1) begin
                        clock_count <= {COUNT_WIDTH{1'b0}};
                        state <= S_IDLE;
                        if (rx_sync) begin
                            data_o <= shift_register;
                            data_valid_o <= 1'b1;
                        end else begin
                            frame_error_o <= 1'b1;
                        end
                    end else begin
                        clock_count <= clock_count + 1'b1;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end
endmodule
