/*
 * Laptop capture request: 'S'
 * Reply: A5 5A, then 4096 grayscale pixels in row order
 * Completion pulse after the last pixel; timeout on missing/incomplete reply
 */
module camera_capture (
    input clk,
    input reset,
    input start,
    input [7:0] rx_data,
    input rx_valid,
    input tx_busy,
    output tx_start,
    input [11:0] rd_address,
    output [7:0] rd_data,
    output pixel_write,
    output [11:0] pixel_address,
    output reg image_valid,
    output busy,
    output reg timeout
);
  parameter integer CLK_HZ = 50000000;
  parameter integer TIMEOUT_MS = 5000;

  localparam [1:0] IDLE = 2'd0, HEADER_1 = 2'd1, HEADER_2 = 2'd2, PIXELS = 2'd3;
  localparam integer TIMEOUT_CYCLES = (CLK_HZ / 1000) * TIMEOUT_MS;

  reg  [ 1:0] state;
  reg  [11:0] write_address;  // Next pixel location, 0-4095
  reg  [31:0] count;  // Clocks since capture request
  wire timed_out = busy && (count == TIMEOUT_CYCLES - 1);
  // New request only while capture and transmitter idle
  assign tx_start = start && !busy && !tx_busy;
  // One write per pixel byte; no writes during reset or timeout
  assign pixel_write = !reset && (state == PIXELS) && rx_valid && !timed_out;
  assign pixel_address = write_address;

  assign busy = (state != IDLE);

  // Pixel storage + separate display read port
  image_ram memory (
      .clk(clk),
      .write_enable(pixel_write),
      .write_address(write_address),
      .write_data(rx_data),
      .rd_address(rd_address),
      .rd_data(rd_data)
  );

  // One deadline for the header and all 4096 pixels
  always @(posedge clk) begin : capture_timer
    if (reset || !busy) count <= 32'b0;
    else count <= count + 1'b1;
  end

  // Header search, then exactly 4096 pixel bytes
  // TODO: replkace all 'd0's with 'b0's
  always @(posedge clk) begin : capture_state
    if (reset) begin
      state <= IDLE;
      write_address <= 12'b0;
      image_valid <= 1'b0;
      timeout <= 1'b0;
    end else begin
      image_valid <= 1'b0;  // Completion pulse cleared on the next clock
      if (timed_out) begin
        // Abort capture; timeout held until reset or a new request
        state   <= IDLE;
        timeout <= 1'b1;
      end else begin
        case (state)
          IDLE: begin
            if (tx_start) begin
              state <= HEADER_1;
              write_address <= 12'b0;
              timeout <= 1'b0;
            end
          end
          HEADER_1: begin
            // Skip incoming bytes until A5
            if (rx_valid && rx_data == 8'hA5) state <= HEADER_2;
          end
          HEADER_2: begin
            // Expect 5A; another A5 keeps the partial header
            if (rx_valid) begin
              if (rx_data == 8'h5A) state <= PIXELS;
              else if (rx_data != 8'hA5) state <= HEADER_1;
            end
          end
          PIXELS: begin
            if (rx_valid) begin
              if (write_address == 12'd4095) begin
                // Final pixel written to memory on this clock edge
                state <= IDLE;
                image_valid <= 1'b1;
              end else write_address <= write_address + 1'b1;
            end
          end
          default: state <= IDLE;
        endcase
      end
    end
  end
endmodule
