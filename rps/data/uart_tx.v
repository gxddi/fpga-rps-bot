/*
 * Send eight data bits, no parity, and one stop bit, least significant first.
 */
module uart_tx #(
    parameter integer CLK_HZ = 50000000,
    parameter integer BAUD   = 115200
) (
    input clk,
    input reset,  // Synchronous, active-high
    input [7:0] data,
    input start,  // One clock pulse, ignored while busy
    output reg txd,  // Serial output, idles high
    output busy  // High until the byte is sent
);

  localparam integer CLKS_PER_BIT = CLK_HZ / BAUD;
  localparam integer BIT_LAST     = CLKS_PER_BIT - 1;

  reg [ 9:0] shift;  // {stop bit, data, start bit}, sent from bit 0
  reg [ 3:0] bits_left;
  reg [15:0] count;

  assign busy = (bits_left != 4'd0);

  // Bit timing and serial shift register
  always @(posedge clk) begin : serial_state
    if (reset) begin
      txd       <= 1'b1;
      shift     <= 10'h3FF;
      bits_left <= 4'd0;
      count     <= 16'd0;
    end else if (bits_left == 4'd0) begin
      txd   <= 1'b1;
      count <= 16'd0;
      if (start) begin
        shift     <= {1'b1, data, 1'b0};
        bits_left <= 4'd10;
      end
    end else begin
      txd <= shift[0];
      if (count == BIT_LAST) begin
        count     <= 16'd0;
        shift     <= {1'b1, shift[9:1]};
        bits_left <= bits_left - 4'd1;
      end else count <= count + 16'd1;
    end
  end

endmodule
