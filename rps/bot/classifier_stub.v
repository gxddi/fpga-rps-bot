/*
 * Stand-in for the hand-gesture classifier until the real one is loaded.
 * It reports the move set on two switches instead of looking at the picture:
 * 00 = none, 01 = rock, 10 = paper, 11 = scissors.
 * done pulses one clock after start, with move holding the answer.
 * The real classifier replaces this module and keeps the same connections.
 */
module classifier_stub (
    input clk,
    input reset,
    input start,  // One clock pulse when capture finishes
    input [1:0] switches,
    output reg done,  // One clock pulse when move is ready
    output reg [1:0] move
);

  reg [1:0] switches_meta, switches_sync;

  // Switches change at any time; synchronize them before use
  always @(posedge clk) begin : answer
    if (reset) begin
      switches_meta <= 2'd0;
      switches_sync <= 2'd0;
      done <= 1'b0;
      move <= 2'd0;
    end else begin
      switches_meta <= switches;
      switches_sync <= switches_meta;
      done <= start;
      if (start) move <= switches_sync;
    end
  end
endmodule
