/*
 * Draw the result of a round as text above and below the picture, on the
 * same 160x120 grid as start_display. The picture covers grid rows 28..91,
 * so the four text lines use rows 6..23 and 98..115 and never overlap it.
 * Above: what the bot saw and what it played. Below: the question of who
 * won with the two verdict keys, then the verdict and both scores, and
 * a few seconds later the invitation to play again.
 * on is high where a letter is drawn; rgb is that line's colour.
 * Strings are padded to 20 characters; len is the number actually used.
 */
module result_display (
    input [1:0] status,  // 1 thinking, 2 asking, 3 finished
    input [1:0] player_move,
    bot_move,  // 1 = rock, 2 = paper, 3 = scissors
    input [1:0] winner,  // 1 = bot, 2 = player
    input play_again,  // The verdict has been shown; invite another round
    input [3:0] bot_tens,
    bot_ones,
    player_tens,
    player_ones,
    input [7:0] x,  // 0..159, left to right
    input [6:0] y,  // 0..119, top to bottom
    output [2:0] rgb,  // {red, green, blue}
    output on
);

  // Text for each line
  reg [159:0] saw_str, plays_str, verdict_str, bottom_str;
  reg [4:0] saw_len, plays_len, verdict_len, bottom_len;
  reg [2:0] verdict_rgb;
  // Digits 0..9 are ASCII 0x30..0x39
  wire [159:0] score_str = {"BOT ", 4'h3, bot_tens, 4'h3, bot_ones,
                            "  YOU ", 4'h3, player_tens, 4'h3, player_ones,
                            "      "};

  always @(*) begin : result_text
    saw_str = "                    ";  saw_len = 5'd0;
    plays_str = "                    ";  plays_len = 5'd0;
    verdict_str = "                    ";  verdict_len = 5'd0;
    bottom_str = "                    ";  bottom_len = 5'd0;
    verdict_rgb = 3'b111;

    if (status == 2'd1) begin
      verdict_str = "THINKING            ";  verdict_len = 5'd8;
    end

    // What the bot saw and what it played
    if (status == 2'd2 || status == 2'd3) begin
      case (player_move)
        2'd1: begin
          saw_str = "BOT SAW ROCK        ";  saw_len = 5'd12;
        end
        2'd2: begin
          saw_str = "BOT SAW PAPER       ";  saw_len = 5'd13;
        end
        2'd3: begin
          saw_str = "BOT SAW SCISSORS    ";  saw_len = 5'd16;
        end
        default: begin
          saw_str = "NO HAND SEEN        ";  saw_len = 5'd12;
        end
      endcase
      case (bot_move)
        2'd1: begin
          plays_str = "BOT PLAYS ROCK      ";  plays_len = 5'd14;
        end
        2'd2: begin
          plays_str = "BOT PLAYS PAPER     ";  plays_len = 5'd15;
        end
        2'd3: begin
          plays_str = "BOT PLAYS SCISSORS  ";  plays_len = 5'd18;
        end
        default: begin
          plays_str = "                    ";  plays_len = 5'd0;
        end
      endcase
    end

    // The question, then the verdict and the scores
    if (status == 2'd2) begin
      verdict_str = "WHO WON?            ";  verdict_len = 5'd8;
      bottom_str = "KEY3 BOT  KEY2 YOU  ";  bottom_len = 5'd18;
    end else if (status == 2'd3) begin
      bottom_str = score_str;  bottom_len = 5'd14;
      case (winner)
        2'd1: begin
          verdict_str = "BOT WINS!           ";  verdict_len = 5'd9;
          verdict_rgb = 3'b100;
        end
        2'd2: begin
          verdict_str = "YOU WIN!            ";  verdict_len = 5'd8;
          verdict_rgb = 3'b010;
        end
        default: begin
          verdict_str = "PRESS KEY1 TO RETRY ";  verdict_len = 5'd19;
        end
      endcase
      // After a few seconds the verdict gives way to the invitation
      if (play_again) begin
        verdict_str = "KEY1 TO PLAY AGAIN  ";  verdict_len = 5'd18;
        verdict_rgb = 3'b111;
      end
    end
  end

  // Find the line containing this pixel
  wire in_saw = (y >= 7'd6) && (y < 7'd14);
  wire in_plays = (y >= 7'd16) && (y < 7'd24);
  wire in_verdict = (y >= 7'd98) && (y < 7'd106);
  wire in_bottom = (y >= 7'd108) && (y < 7'd116);
  wire in_line = in_saw | in_plays | in_verdict | in_bottom;

  // The lines never overlap, so one string and one font lookup serve all four
  wire [159:0] str = in_saw ? saw_str : in_plays ? plays_str
                   : in_verdict ? verdict_str : bottom_str;
  wire [4:0] len = in_saw ? saw_len : in_plays ? plays_len
                 : in_verdict ? verdict_len : bottom_len;
  wire [6:0] dy = in_saw ? y - 7'd6 : in_plays ? y - 7'd16
                : in_verdict ? y - 7'd98 : y - 7'd108;

  // Center the text: left edge = 80 - half the line's width (8 px per character)
  wire [7:0] x0 = 8'd80 - {1'b0, len, 2'b00};
  wire [7:0] dx = x - x0; // distance in from the line's left edge
  wire hit = in_line && (x >= x0) && (dx[7:3] < len);

  // Character 0 is the leftmost one, which sits in the top bits of the string.
  // (Clamped so the index always stays inside the string, even off the text.)
  wire [4:0] index = (dx[7:3] <= 5'd19) ? 5'd19 - dx[7:3] : 5'd0;
  wire [7:0] ch = str[{index, 3'b000} +: 8];

  wire [7:0] font_bits;
  start_font font (.ch(ch[6:0]), .row(dy[2:0]), .bits(font_bits));

  assign on = hit & font_bits[3'd7 - dx[2:0]];
  assign rgb = in_saw ? 3'b111       // white
             : in_plays ? 3'b110     // yellow
             : in_verdict ? verdict_rgb
             : 3'b011;               // cyan
endmodule
