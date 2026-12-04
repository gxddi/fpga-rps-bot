/*
 * Scan a 640x480 display at approximately 60 Hz, using a 25 MHz pixel clock.
 * x and y select the pixel to draw. Colors are sampled on VGA_CLK's falling
 * edge and stay steady for the external converter's rising edge.
 * All FPGA logic still uses the 50 MHz input clock.
 */
module vga (clk, reset, red, green, blue, x, y, frame_start,
            VGA_R, VGA_G, VGA_B, VGA_HS, VGA_VS, VGA_BLANK_N, VGA_CLK, VGA_SYNC_N);
  input clk;
  input reset;
  input [7:0] red, green, blue;
  output [9:0] x, y;
  output frame_start; // One clock pulse as x and y wrap to the top-left
  output reg [7:0] VGA_R, VGA_G, VGA_B;
  output reg VGA_HS, VGA_VS, VGA_BLANK_N;
  output VGA_CLK, VGA_SYNC_N;

  localparam [9:0] H_VISIBLE = 10'd640, H_SYNC_START = 10'd656,
                   H_SYNC_END = 10'd752, H_TOTAL = 10'd800;
  localparam [9:0] V_VISIBLE = 10'd480, V_SYNC_START = 10'd490,
                   V_SYNC_END = 10'd492, V_TOTAL = 10'd525;

  reg clk25;
  reg [9:0] h, v;
  wire visible = (h < H_VISIBLE) && (v < V_VISIBLE);

  assign x = h;
  assign y = v;
  assign VGA_CLK = clk25;
  assign VGA_SYNC_N = 1'b0;
  assign frame_start = clk25 && (h == H_TOTAL - 1'b1) && (v == V_TOTAL - 1'b1);

  // Advance once per pixel; the intervening clock allows a RAM read to finish
  always @(posedge clk) begin: scan_position
    if (reset) begin
      clk25 <= 1'b0;
      h <= 10'd0;
      v <= 10'd0;
      VGA_R <= 8'd0;
      VGA_G <= 8'd0;
      VGA_B <= 8'd0;
      VGA_HS <= 1'b1;
      VGA_VS <= 1'b1;
      VGA_BLANK_N <= 1'b0;
    end else begin
      clk25 <= ~clk25;
      if (clk25) begin
        VGA_R <= visible ? red : 8'd0;
        VGA_G <= visible ? green : 8'd0;
        VGA_B <= visible ? blue : 8'd0;
        VGA_BLANK_N <= visible;
        VGA_HS <= ~((h >= H_SYNC_START) && (h < H_SYNC_END));
        VGA_VS <= ~((v >= V_SYNC_START) && (v < V_SYNC_END));

        if (h == H_TOTAL - 1'b1) begin
          h <= 10'd0;
          if (v == V_TOTAL - 1'b1)
            v <= 10'd0;
          else
            v <= v + 1'b1;
        end else
          h <= h + 1'b1;
      end
    end
  end
endmodule
