/*
 * When classification finishes, answer with the move that beats the one
 * reported. The player then says who really won: one key gives the round
 * to the bot, the other to the player. Accept one verdict per result while
 * verdict input is enabled. A few seconds after the verdict, play_again
 * goes high so the screen can invite the player to start another round.
 * Moves: 0 = none recognised, 1 = rock, 2 = paper, 3 = scissors.
 * status: 0 = no result, 2 = waiting for the verdict, 3 = round finished.
 * winner: 0 = nobody, 1 = bot, 2 = player. (AI)
 */
module bot_logic (
    input clk,
    input reset,
    input classify_done,  // One clock pulse when classified_move is ready
    input [1:0] classified_move,
    input verdict_enabled,
    input bot_won_key,
    player_won_key,  // Verdict keys, high while pressed
    output reg [1:0] status,
    output reg [1:0] player_move,
    bot_move,
    output reg [1:0] winner,
    output reg play_again,  // High once the verdict has been shown for a while
    output reg [3:0] bot_tens,
    bot_ones,  // Rounds won by the bot, 00..99
    output reg [3:0] player_tens,
    player_ones  // Rounds won by the player, 00..99
);

  parameter integer CLK_HZ = 50000000;
  parameter integer PROMPT_DELAY_MS = 3000;  // How long the verdict shows alone

  localparam [1:0] WAITING = 2'd0, ASKING = 2'd2, DONE = 2'd3;
  localparam [1:0] NONE = 2'd0, ROCK = 2'd1, PAPER = 2'd2, SCISSORS = 2'd3;
  localparam [1:0] NOBODY = 2'd0, BOT = 2'd1, PLAYER = 2'd2;
  localparam integer PROMPT_CYCLES = (CLK_HZ / 1000) * PROMPT_DELAY_MS;

  reg [1:0] winning_move;
  reg [1:0] bot_key_sync, player_key_sync;
  reg armed; // Both keys have been seen released since the question was asked
  reg [31:0] prompt_count;
  wire bot_key = bot_key_sync[1];
  wire player_key = player_key_sync[1];

  // One point per round: only while asking, and only for a fresh key press
  wire asking = (status == ASKING) && verdict_enabled && !classify_done;
  wire bot_point = asking && armed && bot_key;
  wire player_point = asking && armed && !bot_key && player_key;

  // The move that beats the one the classifier reported
  always @(*) begin : winning_move_logic
    case (classified_move)
      ROCK: winning_move = PAPER;
      PAPER: winning_move = SCISSORS;
      SCISSORS: winning_move = ROCK;
      default: winning_move = NONE;
    endcase
  end

  // Keys are pressed at any time; synchronize them before use
  always @(posedge clk) begin : key_synchronizers
    if (reset) begin
      bot_key_sync <= 2'b00;
      player_key_sync <= 2'b00;
    end else begin
      bot_key_sync <= {bot_key_sync[0], bot_won_key};
      player_key_sync <= {player_key_sync[0], player_won_key};
    end
  end

  // Start a new result on classify_done and record at most one verdict
  always @(posedge clk) begin : round_state
    if (reset) begin
      status <= WAITING;
      player_move <= NONE;
      bot_move <= NONE;
      winner <= NOBODY;
      armed <= 1'b0;
    end else if (classify_done) begin
      player_move <= classified_move;
      bot_move <= winning_move;
      winner <= NOBODY;
      armed <= 1'b0;
      // Without a recognised move there is nothing to judge
      status <= (classified_move == NONE) ? DONE : ASKING;
    end else if (bot_point) begin
      winner <= BOT;
      status <= DONE;
    end else if (player_point) begin
      winner <= PLAYER;
      status <= DONE;
    end else if (asking && !bot_key && !player_key) begin
      armed <= 1'b1;
    end
  end

  // Count from the verdict; a new result or a round nobody won clears the prompt
  always @(posedge clk) begin : play_again_timer
    if (reset || classify_done || status != DONE || winner == NOBODY) begin
      prompt_count <= 32'd0;
      play_again <= 1'b0;
    end else if (prompt_count == PROMPT_CYCLES - 1) begin
      play_again <= 1'b1;
    end else begin
      prompt_count <= prompt_count + 1'b1;
    end
  end

  // Scores in decimal, stopping at 99
  always @(posedge clk) begin : scores
    if (reset) begin
      bot_tens <= 4'd0;
      bot_ones <= 4'd0;
      player_tens <= 4'd0;
      player_ones <= 4'd0;
    end else begin
      if (bot_point) begin
        if (bot_ones != 4'd9)
          bot_ones <= bot_ones + 1'b1;
        else if (bot_tens != 4'd9) begin
          bot_ones <= 4'd0;
          bot_tens <= bot_tens + 1'b1;
        end
      end
      if (player_point) begin
        if (player_ones != 4'd9)
          player_ones <= player_ones + 1'b1;
        else if (player_tens != 4'd9) begin
          player_ones <= 4'd0;
          player_tens <= player_tens + 1'b1;
        end
      end
    end
  end
endmodule
