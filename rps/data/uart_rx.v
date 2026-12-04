/*
 * Receive data from UART through GPIO
 */
module uart_rx #(
    parameter integer CLK_HZ = 50000000,
    parameter integer BAUD = 115200  // baud rate, bits per seconds
) (
    input clk,
    input reset,  // Synchronous, active-high
    input rxd,  // Serial input
    output reg [7:0] data,
    output reg valid  // One clock pulse on new byte
);

  localparam integer CLKS_PER_BIT = CLK_HZ / BAUD;
  localparam integer BIT_LAST = CLKS_PER_BIT - 1;  // one bit time
  localparam integer HALF_LAST = CLKS_PER_BIT / 2 - 1;  // half a bit time

  // States
  reg [1:0] state;
  localparam [1:0] S_IDLE  = 2'd0;
  localparam [1:0] S_START = 2'd1;
  localparam [1:0] S_DATA  = 2'd2;
  localparam [1:0] S_STOP  = 2'd3;

  reg rxd_meta, rxd_s;  // two-flop synchroniser
  reg [15:0] count;
  reg [ 2:0] bit_index;
  reg [ 7:0] shift;

  // Bit timing and serial shift register
  always @(posedge clk) begin : serial_state
    if (reset) begin
      rxd_meta  <= 1'b1;
      rxd_s     <= 1'b1;
      state     <= S_IDLE;
      count     <= 16'b0;
      bit_index <= 3'b0;
      shift     <= 8'b0;
      data      <= 8'b0;
      valid     <= 1'b0;
    end else begin
      rxd_meta <= rxd; // fill rxd_meta with bit at pin
      rxd_s    <= rxd_meta; // lag rxd by one clk cycle
      valid    <= 1'b0;

      case (state)
        S_IDLE: begin  // initial state
          count <= 16'd0;
          if (!rxd_s)  // 0 rxd indicates start bit
            state <= S_START;
        end

        // Wait to the middle of the start bit and check it is still low.
        S_START: begin
          if (count == HALF_LAST) begin
            count <= 16'd0;
            if (!rxd_s) begin
              bit_index <= 3'b0;
              state     <= S_DATA;
            end else state <= S_IDLE;  // it was only a glitch
          end else count <= count + 16'd1;
        end

        // One bit time later we are in the middle of each data bit.
        S_DATA: begin
          if (count == BIT_LAST) begin
            count <= 16'd0;
            shift <= {rxd_s, shift[7:1]};  // least significant bit first
            if (bit_index == 3'd7) state <= S_STOP;
            else bit_index <= bit_index + 3'd1;
          end else count <= count + 16'd1;
        end

        S_STOP: begin
          if (count == BIT_LAST) begin
            count <= 16'd0;
            state <= S_IDLE;
            if (rxd_s) begin  // a proper stop bit
              data  <= shift;
              valid <= 1'b1;
            end
          end else count <= count + 16'd1;
        end
      endcase
    end
  end

endmodule
