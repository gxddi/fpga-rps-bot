`timescale 1ns / 1ps

/*
 * Exercise the board top level through its key, UART, and VGA pins.
 * Check sequence screens, every image pixel, repeated capture, timeout,
 * and the game loop's answer, verdict keys, both scores, and the
 * play-again prompt for each round.
 */
module testbench;
  reg clk = 0;
  always #10 clk = ~clk;

  reg [3:0] key = 4'b1110;
  reg rxd = 1;
  tri [1:0] gpio;
  assign gpio[0] = rxd;
  wire [9:0] leds;
  wire [7:0] red, green, blue;
  wire hs, vs, pixel_clk, blank, sync_n;

  // Faster UART; each word still spans a full VGA frame.
  localparam integer BIT_CLOCKS = 16;
  rps #(.CLK_HZ(1600000), .BAUD(100000), .STEP_MS(600),
        .CAPTURE_TIMEOUT_MS(1200), .PROMPT_DELAY_MS(2)) dut (
    .CLOCK_50(clk), .KEY(key), .GPIO_0(gpio), .LEDR(leds),
    .VGA_R(red), .VGA_G(green), .VGA_B(blue),
    .VGA_HS(hs), .VGA_VS(vs), .VGA_CLK(pixel_clk),
    .VGA_BLANK_N(blank), .VGA_SYNC_N(sync_n)
  );

  integer requests = 0, images = 0, picture_pixels = 0;
  integer image_offset = 0;
  reg [6:0] screens_seen = 0;
  reg previous_valid = 0, previous_done = 0;
  reg model_ack = 0, model_nak = 0;
  integer results = 0;

  // Count complete images and record which screens actually reach the display.
  always @(posedge clk) begin: capture_monitor
    if (key[0]) begin
      if (dut.image_valid && previous_valid)
        $fatal(1, "image_valid must last only one clock");
      if (dut.classify_done) begin
        if (previous_done || results >= images)
          $fatal(1, "Unexpected classifier result");
        results = results + 1;
      end
      if (dut.image_valid)
        images = images + 1;
      previous_valid = dut.image_valid;
      previous_done = dut.classify_done;
      screens_seen[dut.display_phase] = 1'b1;
    end else
      previous_valid = 0;
  end

  /*
   * An independent pattern varies with both row and column, so addressing
   * mistakes and one-pixel shifts produce a different expected value.
   */
  function [7:0] pixel_value;
    input integer address, offset;
    begin
      pixel_value = (address % 64) * 3 + (address / 64) * 5 + offset;
    end
  endfunction

  // Compare the real VGA outputs against the scan position before it advances.
  integer x, y, address;
  reg expected_blank, expected_hs, expected_vs;
  reg check_picture, text_rows;
  reg [7:0] expected_gray;
  always @(posedge clk) begin: vga_monitor
    if (key[0] && dut.screen.clk25) begin
      x = dut.x;
      y = dut.y;
      expected_blank = (x < 640) && (y < 480);
      expected_hs = !((x >= 656) && (x < 752));
      expected_vs = !((y >= 490) && (y < 492));
      check_picture = (dut.display_phase == 5);
      // Result text is drawn in these rows, above and below the picture.
      text_rows = (y >= 24 && y < 96) || (y >= 392 && y < 464);
      expected_gray = 0;
      if (check_picture && x >= 192 && x < 448 && y >= 112 && y < 368) begin
        address = ((y - 112) / 4) * 64 + (x - 192) / 4;
        expected_gray = pixel_value(address, image_offset);
        picture_pixels = picture_pixels + 1;
      end
      #1;
      if (blank !== expected_blank || hs !== expected_hs || vs !== expected_vs)
        $fatal(1, "VGA timing mismatch at (%0d,%0d)", x, y);
      if (sync_n !== 0)
        $fatal(1, "Unexpected composite sync");
      if (!expected_blank && {red, green, blue} !== 24'd0)
        $fatal(1, "VGA must be black during blanking");
      if (check_picture && !text_rows &&
          (red !== expected_gray || green !== expected_gray || blue !== expected_gray))
        $fatal(1, "Picture (%0d,%0d): expected %0d, got %0d/%0d/%0d",
               x, y, expected_gray, red, green, blue);
    end
  end

  // Decode the request pin without using the production UART receiver.
  reg [7:0] request;
  integer bit_number;
  initial forever begin
    @(negedge gpio[1]);
    repeat (BIT_CLOCKS / 2) @(negedge clk);
    if (gpio[1] !== 0) $fatal(1, "Invalid request start bit");
    for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1) begin
      repeat (BIT_CLOCKS) @(negedge clk);
      request[bit_number] = gpio[1];
    end
    repeat (BIT_CLOCKS) @(negedge clk);
    if (gpio[1] !== 1) $fatal(1, "Invalid response stop bit");
    case (request)
      8'h53: requests = requests + 1;
      8'h06: model_ack = 1;
      8'h15: model_nak = 1;
      default: $fatal(1, "Unexpected serial response %h", request);
    endcase
  end

  /*
   * Drive a laptop byte using eight data bits, no parity, and one stop bit.
   */
  task send_byte;
    input [7:0] value;
    integer bit_index;
    begin
      @(negedge clk); rxd = 0;
      repeat (BIT_CLOCKS) @(negedge clk);
      for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
        rxd = value[bit_index];
        repeat (BIT_CLOCKS) @(negedge clk);
      end
      rxd = 1;
      repeat (BIT_CLOCKS) @(negedge clk);
    end
  endtask

  // Pass channel 0 through each convolution and score its pooled mean.
  // The three test images have means 171, 179, and 180 respectively.
  task send_test_model;
    input corrupt;
    integer address, byte_number, bit_number;
    reg [31:0] word;
    reg [7:0] value;
    reg [15:0] crc;
    begin
      send_byte("R"); send_byte("P"); send_byte("S"); send_byte("M");
      crc = 16'hffff;
      for (address = 0; address < 4806; address = address + 1) begin
        case (address)
          4, 76, 1228: word = 1;
          4680: word = -2;
          4704: word = 2;
          4800: word = 350;
          4801: word = -359;
          default: word = 0;
        endcase
        for (byte_number = 0; byte_number < 4; byte_number = byte_number + 1) begin
          value = word[8 * byte_number +: 8];
          send_byte(value);
          for (bit_number = 7; bit_number >= 0; bit_number = bit_number - 1)
            crc = (crc << 1) ^ ((crc[15] ^ value[bit_number]) ? 16'h1021 : 16'h0);
        end
      end
      send_byte(crc[7:0] ^ {7'b0, corrupt});
      send_byte(crc[15:8]);
    end
  endtask

  /*
   * Hold KEY1 briefly, then release.
   */
  task press_key;
    begin
      @(negedge clk); key[1] = 0;
      repeat (24) @(negedge clk);
      key[1] = 1;
      repeat (24) @(negedge clk);
    end
  endtask

  /*
   * Press a verdict key: KEY3 gives the round to the bot, KEY2 to the player.
   */
  task press_verdict;
    input integer number;
    begin
      @(negedge clk); key[number] = 0;
      repeat (24) @(negedge clk);
      key[number] = 1;
      repeat (24) @(negedge clk);
    end
  endtask

  /*
   * Send one complete picture, including noise before a valid header.
   */
  task send_picture;
    input integer offset;
    integer index;
    begin
      image_offset = offset;
      send_byte(8'h00);
      send_byte(8'hA5);
      send_byte(8'hA5);
      send_byte(8'h5A);
      for (index = 0; index < 4096; index = index + 1) begin
        if (index == 100) press_key(); // This press must be ignored while busy.
        send_byte(pixel_value(index, offset));
        if (index < 4095 && dut.phase != 4)
          $fatal(1, "Displayed an incomplete picture");
      end
    end
  endtask

  initial begin: test_flow
    repeat (8) @(negedge clk);
    key[0] = 1;
    press_key();
    if (dut.phase != 0 || leds[3]) $fatal(1, "Round started before loading a model");
    send_test_model(1);
    wait (model_nak);
    if (leds[3]) $fatal(1, "Corrupt model was accepted");
    send_test_model(0);
    wait (model_ack);
    if (!leds[3]) $fatal(1, "Valid model did not become ready");
    press_key();
    wait (requests == 1);
    wait (dut.display_phase == 4);
    @(negedge clk); key[3] = 0; // A key held before classification can't decide the round.
    send_picture(0);
    wait (dut.phase == 5);
    wait (dut.classify_done);
    repeat (2) @(posedge dut.frame_start);
    repeat (10) @(negedge clk);
    if (images != 1 || requests != 1 || leds[1] || picture_pixels < 65536)
      $fatal(1, "First capture/display did not finish");
    if ((screens_seen & 7'b0111111) != 7'b0111111)
      $fatal(1, "Some start screens were never displayed: %b", screens_seen);
    if (dut.phase != 5) $fatal(1, "Picture did not remain visible");
    // The first picture is classified as rock, so the bot answers paper.
    if (dut.game_status != 2 || dut.player_move != 1 || dut.bot_move != 2 ||
        dut.bot_ones != 0 || dut.player_ones != 0)
      $fatal(1, "Game loop did not answer rock with paper and wait for a verdict");
    @(negedge clk); key[3] = 1;
    repeat (4) @(negedge clk);
    press_verdict(3);
    if (dut.game_status != 3 || dut.winner != 1 ||
        dut.bot_ones != 1 || dut.player_ones != 0)
      $fatal(1, "KEY3 did not give the round to the bot");
    press_verdict(2); // A second verdict in the same round must be ignored.
    press_verdict(3);
    if (dut.winner != 1 || dut.bot_ones != 1 || dut.player_ones != 0)
      $fatal(1, "A round was scored more than once");
    // The verdict stays on screen alone, then the play-again prompt appears.
    if (dut.play_again) $fatal(1, "Play-again prompt appeared too early");
    repeat (3300) @(negedge clk);
    if (!dut.play_again || dut.game_status != 3 || dut.winner != 1)
      $fatal(1, "Play-again prompt did not appear after the verdict");

    press_key();
    wait (requests == 2);
    wait (dut.display_phase == 4);
    send_picture(37);
    wait (dut.phase == 5);
    wait (dut.classify_done);
    repeat (2) @(posedge dut.frame_start);
    repeat (10) @(negedge clk);
    if (images != 2 || requests != 2 || leds[1])
      $fatal(1, "Second capture did not finish");
    if (dut.game_status != 2 || dut.player_move != 3 || dut.bot_move != 1)
      $fatal(1, "Game loop did not answer scissors with rock");
    if (dut.play_again) $fatal(1, "A new round did not clear the play-again prompt");
    press_verdict(2); // The classifier was wrong this time: the player won.
    if (dut.game_status != 3 || dut.winner != 2 ||
        dut.bot_ones != 1 || dut.player_ones != 1)
      $fatal(1, "KEY2 did not give the round to the player");

    // A truncated frame must time out without displaying partially written RAM.
    press_key();
    wait (requests == 3);
    send_byte(8'hA5); send_byte(8'h5A); send_byte(8'h80);
    wait (dut.phase == 6);
    if (images != 2 || !leds[1]) $fatal(1, "Partial frame accepted");
    press_verdict(3); // No picture, so there is no round to judge.
    if (dut.game_status != 0 || dut.bot_ones != 1 || dut.player_ones != 1)
      $fatal(1, "A timed-out capture must not be played or scored");

    // The held timeout from the previous attempt must not spoil a retry.
    press_key();
    wait (requests == 4);
    wait (dut.display_phase == 4);
    send_picture(91);
    wait (dut.phase == 5);
    wait (dut.classify_done);
    repeat (2) @(posedge dut.frame_start);
    repeat (10) @(negedge clk);
    if (images != 3 || requests != 4 || leds[1]) $fatal(1, "Retry failed");
    if (dut.game_status != 2 || dut.player_move != 2 || dut.bot_move != 3 ||
        dut.winner != 0 || dut.bot_ones != 1 || dut.player_ones != 1)
      $fatal(1, "Retry should classify paper, answer scissors, and wait for a verdict");

    // Reset must hide the stored picture and return to the ready screen.
    key[0] = 0;
    repeat (8) @(negedge clk);
    if (dut.phase != 0 || dut.display_phase != 0 || leds != 0 ||
        dut.game_status != 0 || dut.bot_ones != 0 || dut.player_ones != 0)
      $fatal(1, "Reset failed");
    $display("PASS: model upload and checksum rejection, three classifier outputs, sequence screens, UART framing, complete images, VGA pixels and sync, busy key, timeout, retry, game loop, verdict keys, play-again prompt, reset");
    $finish;
  end

  initial begin: watchdog
    #2000000000;
    $fatal(1, "Testbench timed out");
  end
endmodule
