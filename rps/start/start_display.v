/*
* Draw the start-sequence text on a 160x120 grid. The VGA output scales
* each grid pixel to 4x4 screen pixels. Strings are padded to their widths.
*/
module start_display (phase, x, y, rgb);
  input [2:0] phase; // From start_sequence
  input [7:0] x; // 0..159, left to right
  input [6:0] y; // 0..119, top to bottom
  output [2:0] rgb; // {red, green, blue}

  // Text and color for each step of the sequence
  reg [159:0] top_str, bot_str;       // 20 characters, left-justified
  reg [79:0]  big_str;                // 10 characters, left-justified
  reg [4:0]   top_len, bot_len;       // characters actually used
  reg [3:0]   big_len;
  reg [2:0]   big_rgb;

  always @(*) begin: phase_text
    case (phase)
      3'd0: begin  // IDLE
        top_str = "ROCK PAPER SCISSORS ";  top_len = 5'd19;
        big_str = "READY?    ";            big_len = 4'd6;  big_rgb = 3'b011;
        bot_str = "PRESS KEY1 TO START ";  bot_len = 5'd19;
      end
      3'd1: begin  // ROCK
        top_str = "GET READY           ";  top_len = 5'd9;
        big_str = "ROCK      ";            big_len = 4'd4;  big_rgb = 3'b110;
        bot_str = "                    ";  bot_len = 5'd0;
      end
      3'd2: begin  // PAPER
        top_str = "GET READY           ";  top_len = 5'd9;
        big_str = "PAPER     ";            big_len = 4'd5;  big_rgb = 3'b110;
        bot_str = "                    ";  bot_len = 5'd0;
      end
      3'd3: begin  // SCISSORS
        top_str = "GET READY           ";  top_len = 5'd9;
        big_str = "SCISSORS  ";            big_len = 4'd8;  big_rgb = 3'b110;
        bot_str = "                    ";  bot_len = 5'd0;
      end
      3'd4: begin  // SHOOT
        top_str = "                    ";  top_len = 5'd0;
        big_str = "SHOOT!    ";            big_len = 4'd6;  big_rgb = 3'b100;
        bot_str = "SHOW YOUR HAND      ";  bot_len = 5'd14;
      end
      3'd6: begin  // NOCAM
        top_str = "                    ";  top_len = 5'd0;
        big_str = "NO CAMERA ";            big_len = 4'd9;  big_rgb = 3'b100;
        bot_str = "CAPTURE TIMED OUT   ";  bot_len = 5'd17;
      end
      default: begin
        top_str = "                    ";  top_len = 5'd0;
        big_str = "          ";            big_len = 4'd0;  big_rgb = 3'b000;
        bot_str = "                    ";  bot_len = 5'd0;
      end
    endcase
  end

  // Find the line containing this pixel
  wire in_top = (y >= 7'd24) && (y < 7'd32);
  wire in_big = (y >= 7'd52) && (y < 7'd68);
  wire in_bot = (y >= 7'd88) && (y < 7'd96);

  wire [6:0] top_dy = y - 7'd24;
  wire [6:0] big_dy = y - 7'd52;
  wire [6:0] bot_dy = y - 7'd88;

  // Center the text: left edge = 80 - half the line's width
  wire [7:0] top_x0 = 8'd80 - {1'b0, top_len, 2'b00};    // small: 8 px per character
  wire [7:0] big_x0 = 8'd80 - {1'b0, big_len, 3'b000};   // big:  16 px per character
  wire [7:0] bot_x0 = 8'd80 - {1'b0, bot_len, 2'b00};

  wire [7:0] top_dx = x - top_x0;     // distance in from the line's left edge
  wire [7:0] big_dx = x - big_x0;
  wire [7:0] bot_dx = x - bot_x0;

  // inside the line's characters?
  wire top_hit = in_top && (x >= top_x0) && (top_dx[7:3] < top_len);
  wire big_hit = in_big && (x >= big_x0) && (big_dx[7:4] < big_len);
  wire bot_hit = in_bot && (x >= bot_x0) && (bot_dx[7:3] < bot_len);

  // Find the character under this pixel
  // Character 0 is the leftmost one, which sits in the top bits of the string.
  // (Clamped so the index always stays inside the string, even off the text.)
  wire [4:0] top_i = (top_dx[7:3] <= 5'd19) ? 5'd19 - top_dx[7:3] : 5'd0;
  wire [3:0] big_i = (big_dx[7:4] <= 4'd9)  ? 4'd9  - big_dx[7:4] : 4'd0;
  wire [4:0] bot_i = (bot_dx[7:3] <= 5'd19) ? 5'd19 - bot_dx[7:3] : 5'd0;

  wire [7:0] top_ch = top_str[{top_i, 3'b000} +: 8];
  wire [7:0] big_ch = big_str[{big_i, 3'b000} +: 8];
  wire [7:0] bot_ch = bot_str[{bot_i, 3'b000} +: 8];

  // The three lines never overlap, so one font lookup serves all of them.
  // Big letters use each font pixel twice in each direction.
  wire [7:0] ch  = in_big ? big_ch      : in_top ? top_ch      : bot_ch;
  wire [2:0] row = in_big ? big_dy[3:1] : in_top ? top_dy[2:0] : bot_dy[2:0];
  wire [2:0] col = in_big ? big_dx[3:1] : in_top ? top_dx[2:0] : bot_dx[2:0];

  wire [7:0] font_bits;
  start_font font (.ch(ch[6:0]), .row(row), .bits(font_bits));

  wire text_on = (top_hit | big_hit | bot_hit) & font_bits[3'd7 - col];
  wire border  = (x < 8'd2) || (x >= 8'd158) || (y < 7'd2) || (y >= 7'd118);

  assign rgb = text_on ? (in_big ? big_rgb : 3'b111)     // small text is white
       : border  ? big_rgb
       :           3'b000;

endmodule
