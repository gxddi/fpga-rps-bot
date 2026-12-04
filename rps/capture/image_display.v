/*
 * Display the 64x64 picture as a centered 256x256 square.
 * Each stored pixel covers 4x4 screen pixels; the surrounding area is black.
 * VGA holds x and y for two clocks, allowing the RAM's one-clock read delay.
 */
module image_display (
    x,
    y,
    rd_data,
    rd_address,
    gray
);
  input [9:0] x, y;
  input [7:0] rd_data;
  output [11:0] rd_address;
  output [7:0] gray;

  wire inside_image = (x >= 10'd192) && (x < 10'd448) && (y >= 10'd112) && (y < 10'd368);
  wire [9:0] image_x = x - 10'd192;
  wire [9:0] image_y = y - 10'd112;

  // Dropping two bits scales by four; concatenation gives y*64 + x
  assign rd_address = inside_image ? {image_y[7:2], image_x[7:2]} : 12'd0;
  assign gray = inside_image ? rd_data : 8'd0;
endmodule
