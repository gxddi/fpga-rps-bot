/*
 * Store one 64x64 grayscale image in block RAM.
 * Capture writes pixels while the display has its own read address.
 * rd_data is ready one clock after rd_address. Do not reset the array;
 * its contents become valid when capture completes.
 */
module image_ram (
    clk,
    write_enable,
    write_address,
    write_data,
    rd_address,
    rd_data
);
  input clk;
  input write_enable;
  input [11:0] write_address;
  input [7:0] write_data;
  input [11:0] rd_address;
  output reg [7:0] rd_data;

  reg [7:0] pixels[0:4095];

  always @(posedge clk) begin : memory_ports
    if (write_enable) pixels[write_address] <= write_data;
    rd_data <= pixels[rd_address];
  end
endmodule
