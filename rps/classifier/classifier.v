/*
 * 64x64 grayscale -> three 3x3 convolution/ReLU/2x2 max-pool blocks
 * -> spatial average -> three scores. One multiply-accumulate datapath
 * is shared by all layers. Feature maps are stored channel first.
 */
module classifier (
    input clk,
    input reset,
    input start,
    input pixel_write,
    input [11:0] pixel_address,
    input [7:0] pixel_data,
    output reg [12:0] model_address,
    input [31:0] model_data,
    output reg done,
    output reg [1:0] move
);
  localparam [3:0] IDLE = 4'd0, SHIFT_ADDRESS = 4'd1, SHIFT_READ = 4'd2,
                   BIAS_ADDRESS = 4'd3, BIAS_READ = 4'd4, TAP_ADDRESS = 4'd5,
                   TAP_READ = 4'd6, FINISH_OUTPUT = 4'd7;
  localparam [12:0] FIRST_BIAS = 13'd4752, FIRST_SHIFT = 13'd4803;

  reg [3:0] state;
  reg [1:0] layer;
  reg [4:0] out_channel, in_channel;
  reg [4:0] pool_x, pool_y;
  reg [1:0] pool_offset, tap_x, tap_y;
  reg [12:0] first_weight, weight_address;
  reg [4:0] activation_shift;
  reg signed [31:0] accumulator, best_score;
  reg [7:0] pool_max;
  reg [13:0] spatial_sum;

  // The first bank holds the captured pixels, then the second pooled map.
  reg [7:0] bank_a [0:4095];
  reg [7:0] bank_b [0:8191];
  reg [7:0] bank_a_data, bank_b_data;
  reg [7:0] means [0:23];

  reg [6:0] input_side;
  reg [4:0] last_input, last_output;
  reg [12:0] bias_base;
  always @(*) begin
    case (layer)
      2'd0: begin
        input_side = 7'd64;
        last_input = 5'd0;
        last_output = 5'd7;
        bias_base = FIRST_BIAS;
      end
      2'd1: begin
        input_side = 7'd32;
        last_input = 5'd7;
        last_output = 5'd15;
        bias_base = FIRST_BIAS + 13'd8;
      end
      2'd2: begin
        input_side = 7'd16;
        last_input = 5'd15;
        last_output = 5'd23;
        bias_base = FIRST_BIAS + 13'd24;
      end
      default: begin
        input_side = 7'd0;
        last_input = 5'd23;
        last_output = 5'd2;
        bias_base = FIRST_BIAS + 13'd48;
      end
    endcase
  end

  wire linear = (layer == 3);
  wire signed [7:0] input_x = $signed({2'b0, pool_x, pool_offset[0]})
                            + $signed({6'b0, tap_x}) - 8'sd1;
  wire signed [7:0] input_y = $signed({2'b0, pool_y, pool_offset[1]})
                            + $signed({6'b0, tap_y}) - 8'sd1;
  wire in_bounds = !input_x[7] && !input_y[7]
                   && input_x[6:0] < input_side && input_y[6:0] < input_side;
  wire [11:0] bank_a_address = (layer == 0)
      ? {input_y[5:0], input_x[5:0]}
      : {in_channel[3:0], input_y[3:0], input_x[3:0]};
  wire [12:0] bank_b_address = {in_channel[2:0], input_y[4:0], input_x[4:0]};

  wire [7:0] activation = linear ? means[in_channel]
      : !in_bounds ? 8'd0 : (layer == 1) ? bank_b_data : bank_a_data;
  wire signed [8:0] unsigned_activation = $signed({1'b0, activation});
  wire signed [7:0] weight = model_data[7:0];
  wire signed [16:0] product = unsigned_activation * weight;
  wire signed [31:0] extended_product = {{15{product[16]}}, product};

  wire signed [31:0] scaled = accumulator >>> activation_shift;
  wire [7:0] relu = scaled[31] ? 8'd0 : (scaled > 32'sd255) ? 8'd255 : scaled[7:0];
  wire [7:0] pooled = (relu > pool_max) ? relu : pool_max;
  wire [13:0] sum_with_pool = spatial_sum + {6'b0, pooled};
  wire store_pool = (state == FINISH_OUTPUT) && (pool_offset == 3);
  wire [5:0] pool_last = input_side[6:1] - 6'd1;
  wire last_position = (pool_x == pool_last) && (pool_y == pool_last);

  always @(*) begin
    case (state)
      SHIFT_ADDRESS: model_address = FIRST_SHIFT + {11'b0, layer};
      BIAS_ADDRESS: model_address = bias_base + {8'b0, out_channel};
      default: model_address = weight_address;
    endcase
  end

  always @(posedge clk) begin
    if (pixel_write)
      bank_a[pixel_address] <= pixel_data;
    else if (store_pool && layer == 1)
      bank_a[{out_channel[3:0], pool_y[3:0], pool_x[3:0]}] <= pooled;
    if (store_pool && layer == 0)
      bank_b[{out_channel[2:0], pool_y, pool_x}] <= pooled;
    if (store_pool && layer == 2 && last_position)
      means[out_channel] <= sum_with_pool[13:6];

    bank_a_data <= bank_a[bank_a_address];
    bank_b_data <= bank_b[bank_b_address];
  end

  always @(posedge clk) begin
    if (reset) begin
      state <= IDLE;
      done <= 0;
      move <= 0;
    end else begin
      done <= 0;
      case (state)
        IDLE: if (start) begin
          layer <= 0;
          out_channel <= 0;
          pool_x <= 0;
          pool_y <= 0;
          pool_offset <= 0;
          pool_max <= 0;
          spatial_sum <= 0;
          first_weight <= 0;
          state <= SHIFT_ADDRESS;
        end
        SHIFT_ADDRESS: state <= SHIFT_READ;
        SHIFT_READ: begin
          activation_shift <= model_data[4:0];
          state <= BIAS_ADDRESS;
        end
        BIAS_ADDRESS: state <= BIAS_READ;
        BIAS_READ: begin
          accumulator <= $signed(model_data);
          weight_address <= first_weight;
          in_channel <= 0;
          tap_x <= 0;
          tap_y <= 0;
          state <= TAP_ADDRESS;
        end
        TAP_ADDRESS: state <= TAP_READ;
        TAP_READ: begin
          accumulator <= accumulator + extended_product;
          if (in_channel == last_input && (linear || (tap_x == 2 && tap_y == 2)))
            state <= FINISH_OUTPUT;
          else begin
            weight_address <= weight_address + 1'b1;
            if (linear) in_channel <= in_channel + 1'b1;
            else if (tap_x != 2) tap_x <= tap_x + 1'b1;
            else begin
              tap_x <= 0;
              if (tap_y != 2) tap_y <= tap_y + 1'b1;
              else begin
                tap_y <= 0;
                in_channel <= in_channel + 1'b1;
              end
            end
            state <= TAP_ADDRESS;
          end
        end
        FINISH_OUTPUT: begin
          state <= BIAS_ADDRESS;
          if (linear) begin
            if (out_channel == 0 || accumulator > best_score) begin
              best_score <= accumulator;
              move <= out_channel[1:0] + 1'b1;
            end
            if (out_channel == last_output) begin
              done <= 1;
              state <= IDLE;
            end else begin
              out_channel <= out_channel + 1'b1;
              first_weight <= weight_address + 1'b1;
            end
          end else if (pool_offset != 3) begin
            pool_offset <= pool_offset + 1'b1;
            pool_max <= pooled;
          end else begin
            pool_offset <= 0;
            pool_max <= 0;
            if (layer == 2) spatial_sum <= sum_with_pool;
            if (pool_x != pool_last) pool_x <= pool_x + 1'b1;
            else begin
              pool_x <= 0;
              if (pool_y != pool_last) pool_y <= pool_y + 1'b1;
              else begin
                pool_y <= 0;
                spatial_sum <= 0;
                first_weight <= weight_address + 1'b1;
                if (out_channel != last_output) out_channel <= out_channel + 1'b1;
                else begin
                  out_channel <= 0;
                  layer <= layer + 1'b1;
                  if (layer != 2) state <= SHIFT_ADDRESS;
                end
              end
            end
          end
        end
        default: state <= IDLE;
      endcase
    end
  end
endmodule
