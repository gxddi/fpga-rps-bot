/*
 * Step through ROCK, PAPER, SCISSORS, SHOOT when the start button is pressed.
 * shoot asks the capture module for a picture. Phase 5 displays that picture;
 * phase 6 reports a timeout. Both wait for another press to start again.
 */
module start_sequence (clk, reset, start, image_valid, timeout, phase, shoot);
  input clk;
  input reset;
  input start;
  input image_valid;
  input timeout;
  output reg [2:0] phase;
  output reg shoot;

  parameter integer CLK_HZ = 50000000;
  parameter integer STEP_MS = 700;

  localparam [2:0] IDLE = 3'd0, ROCK = 3'd1, PAPER = 3'd2,
                   SCISSORS = 3'd3, SHOOT = 3'd4, IMAGE = 3'd5, ERROR = 3'd6;
  localparam integer STEP_CYCLES = (CLK_HZ / 1000) * STEP_MS;

  reg [31:0] count;
  reg timeout_previous;
  wire step_done = (count == STEP_CYCLES - 1);
  wire new_timeout = timeout && !timeout_previous;

  // Ignore a timeout held over from the previous capture
  always @(posedge clk) begin: timeout_edge
    if (reset)
      timeout_previous <= 1'b0;
    else
      timeout_previous <= timeout;
  end

  // Count one interval for each word, then wait for the camera's response
  always @(posedge clk) begin: sequence_state
    if (reset) begin
      phase <= IDLE;
      count <= 32'd0;
      shoot <= 1'b0;
    end else begin
      shoot <= 1'b0;
      case (phase)
        IDLE, IMAGE, ERROR: begin
          count <= 32'd0;
          if (start)
            phase <= ROCK;
        end
        ROCK, PAPER, SCISSORS: begin
          if (step_done) begin
            count <= 32'd0;
            case (phase)
              ROCK: phase <= PAPER;
              PAPER: phase <= SCISSORS;
              SCISSORS: begin
                phase <= SHOOT;
                shoot <= 1'b1;
              end
            endcase
          end else
            count <= count + 1'b1;
        end
        SHOOT: begin
          if (image_valid)
            phase <= IMAGE;
          else if (new_timeout)
            phase <= ERROR;
        end
        default: begin
          phase <= IDLE;
          count <= 32'd0;
        end
      endcase
    end
  end
endmodule
