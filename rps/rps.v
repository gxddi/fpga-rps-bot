/*
 * Rock, paper, scissors.
 */
module rps (
    input CLOCK_50,  // 50 MHz on-board clock
    input [3:0] KEY,  // Active-low on-board KEYs
    inout [1:0] GPIO_0,  // GPIO pins: [0] receives, [1] is driven by the transmitter
    output [9:0] LEDR,  // On-board LEDs
    output [7:0] VGA_R,
    VGA_G,
    VGA_B,  // VGA RGB outputs
    output VGA_HS,
    VGA_VS,
    VGA_CLK,
    VGA_BLANK_N,
    VGA_SYNC_N
);
  parameter integer CLK_HZ = 50000000;  // clock speed
  parameter integer STEP_MS = 700;
  parameter integer BAUD = 115200;
  parameter integer CAPTURE_TIMEOUT_MS = 5000;
  parameter integer PROMPT_DELAY_MS = 3000;  // verdict shown this long before "play again"

  wire reset = ~KEY[0];  // reset signal
  wire start = ~KEY[1];  // start signal
  wire player_won_key = ~KEY[2];  // verdict: the player won the round
  wire bot_won_key = ~KEY[3];  // verdict: the bot won the round

  wire [7:0] rx_data, model_response;
  wire rx_valid, tx_busy, capture_request, model_response_valid;
  wire model_ready, model_busy, pixel_write;
  wire [11:0] pixel_address;
  wire [12:0] model_address;
  wire [31:0] model_data;
  wire shoot, image_valid, capture_busy, capture_timeout;
  wire [2:0] phase;  // Screen requested by the sequence controller
  wire [9:0] x, y;
  wire frame_start;
  wire [11:0] image_address;
  wire [7:0] image_pixel, image_gray;
  wire [2:0] sequence_rgb;
  reg [2:0] display_phase;  // Screen held for the entire video frame
  wire classify_done;
  wire [1:0] classified_move;  // 0 none, 1 rock, 2 paper, 3 scissors
  wire [1:0] bot_status, player_move, bot_move, winner;
  wire [3:0] bot_tens, bot_ones, player_tens, player_ones;
  wire play_again;  // the verdict has been on screen for PROMPT_DELAY_MS
  reg classification_pending;
  wire picture_active = (phase == 3'd5);
  wire model_receive_enabled = (phase == 0 || picture_active || phase == 6)
                               && !classification_pending;
  wire round_start = start && model_ready && !model_busy && !rx_valid && !classification_pending;
  wire verdict_enabled = picture_active && !classification_pending;
  wire [1:0] game_status = !picture_active ? 2'd0 : classification_pending ? 2'd1 : bot_status;
  wire [2:0] result_rgb;
  wire result_on;

  // The camera and model loader share the serial port.
  uart_rx #(
      .CLK_HZ(CLK_HZ),
      .BAUD  (BAUD)
  ) receiver (
      .clk  (CLOCK_50),
      .reset(reset),
      .rxd  (GPIO_0[0]),
      .data (rx_data),
      .valid(rx_valid)
  );

  uart_tx #(
      .CLK_HZ(CLK_HZ),
      .BAUD  (BAUD)
  ) transmitter (
      .clk  (CLOCK_50),
      .reset(reset),
      .data (model_response_valid ? model_response : 8'h53),  // Camera request: 'S'
      .start(model_response_valid || capture_request),
      .txd  (GPIO_0[1]),
      .busy (tx_busy)
  );

  load_model #(
      .CLK_HZ(CLK_HZ)
  ) model (
      .clk(CLOCK_50),
      .reset(reset),
      .receive_enabled(model_receive_enabled),
      .rx_data(rx_data),
      .rx_valid(rx_valid),
      .read_address(model_address),
      .read_data(model_data),
      .ready(model_ready),
      .busy(model_busy),
      .response_valid(model_response_valid),
      .response(model_response)
  );

  // "Rock, paper, scissors. Shoot!" start sequence
  start_sequence #(
      .CLK_HZ (CLK_HZ),
      .STEP_MS(STEP_MS)
  ) sequence_control (
      .clk(CLOCK_50),
      .reset(reset),
      .start(round_start),
      .image_valid(image_valid),
      .timeout(capture_timeout),
      .phase(phase),
      .shoot(shoot)
  );

  // Ask the laptop for a picture and store the reply in image RAM
  camera_capture #(
      .CLK_HZ(CLK_HZ),
      .TIMEOUT_MS(CAPTURE_TIMEOUT_MS)
  ) camera (
      .clk(CLOCK_50),
      .reset(reset),
      .start(shoot),
      .rx_data(rx_data),
      .rx_valid(rx_valid),
      .tx_busy(tx_busy),
      .tx_start(capture_request),
      .pixel_write(pixel_write),
      .pixel_address(pixel_address),
      .rd_address(image_address),
      .rd_data(image_pixel),
      .image_valid(image_valid),
      .busy(capture_busy),
      .timeout(capture_timeout)
  );

  classifier gesture_classifier (
      .clk(CLOCK_50),
      .reset(reset),
      .start(image_valid),
      .pixel_write(pixel_write),
      .pixel_address(pixel_address),
      .pixel_data(rx_data),
      .model_address(model_address),
      .model_data(model_data),
      .done(classify_done),
      .move(classified_move)
  );

  // Pick a move when classification finishes, then let the player say who won
  bot_logic #(
      .CLK_HZ(CLK_HZ),
      .PROMPT_DELAY_MS(PROMPT_DELAY_MS)
  ) bot (
      .clk(CLOCK_50),
      .reset(reset),
      .classify_done(classify_done),
      .classified_move(classified_move),
      .verdict_enabled(verdict_enabled),
      .bot_won_key(bot_won_key),
      .player_won_key(player_won_key),
      .status(bot_status),
      .player_move(player_move),
      .bot_move(bot_move),
      .winner(winner),
      .play_again(play_again),
      .bot_tens(bot_tens),
      .bot_ones(bot_ones),
      .player_tens(player_tens),
      .player_ones(player_ones)
  );

  // Hide the previous result while the new picture is being classified
  always @(posedge CLOCK_50) begin : classification_status
    if (reset) classification_pending <= 1'b0;
    else if (image_valid) classification_pending <= 1'b1;
    else if (classify_done) classification_pending <= 1'b0;
  end

  // Hold display_phase until frame_start signals that drawing is about to restart at the top-left for vga.v
  always @(posedge CLOCK_50) begin : screen_selection
    if (reset) display_phase <= 3'd0;
    else if (frame_start) display_phase <= phase;
  end

  // Both displays use the same scan position and the same 50 MHz clock
  start_display sequence_display (
      .phase(display_phase),
      .x(x[9:2]),
      .y(y[8:2]),
      .rgb(sequence_rgb)
  );

  image_display picture_display (
      .x(x),
      .y(y),
      .rd_data(image_pixel),
      .rd_address(image_address),
      .gray(image_gray)
  );

  // Result of the round, as text above and below the picture
  result_display result_text (
      .status(game_status),
      .player_move(player_move),
      .bot_move(bot_move),
      .winner(winner),
      .play_again(play_again),
      .bot_tens(bot_tens),
      .bot_ones(bot_ones),
      .player_tens(player_tens),
      .player_ones(player_ones),
      .x(x[9:2]),
      .y(y[8:2]),
      .rgb(result_rgb),
      .on(result_on)
  );

  // Phase 5 is reached only after all 4096 pixels have arrived.
  // The result text sits above and below the picture and never covers it.
  wire show_image = (display_phase == 3'd5);
  wire [2:0] text_rgb = show_image ? result_rgb : sequence_rgb;
  wire show_text = !show_image || result_on;
  wire [7:0] red = show_text ? {8{text_rgb[2]}} : image_gray;
  wire [7:0] green = show_text ? {8{text_rgb[1]}} : image_gray;
  wire [7:0] blue = show_text ? {8{text_rgb[0]}} : image_gray;

  vga screen (
      .clk(CLOCK_50),
      .reset(reset),
      .red(red),
      .green(green),
      .blue(blue),
      .x(x),
      .y(y),
      .frame_start(frame_start),
      .VGA_R(VGA_R),
      .VGA_G(VGA_G),
      .VGA_B(VGA_B),
      .VGA_HS(VGA_HS),
      .VGA_VS(VGA_VS),
      .VGA_CLK(VGA_CLK),
      .VGA_BLANK_N(VGA_BLANK_N),
      .VGA_SYNC_N(VGA_SYNC_N)
  );

  // LED[3:0]: model loaded, showing a picture, capture timeout, capturing.
  assign LEDR = {6'd0, model_ready, show_image, capture_timeout, capture_busy};
endmodule
