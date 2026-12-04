/*
 * Receive RPSM, 4806 little-endian model words, and a little-endian
 * CRC-16/CCITT checksum. The shared UART sends ACK (06) or NAK (15).
 */
module load_model #(
    parameter integer CLK_HZ = 50000000
) (
    input clk,
    input reset,
    input receive_enabled,
    input [7:0] rx_data,
    input rx_valid,
    input [12:0] read_address,
    output reg [31:0] read_data,
    output reg ready,
    output busy,
    output reg response_valid,
    output reg [7:0] response
);
  localparam [1:0] HEADER = 2'd0, PAYLOAD = 2'd1, CRC_LOW = 2'd2, CRC_HIGH = 2'd3;
  localparam [12:0] LAST_WORD = 13'd4805;
  localparam [7:0] ACK = 8'h06, NAK = 8'h15;

  reg [31:0] words [0:LAST_WORD];
  reg [1:0] state, header_index, byte_index;
  reg [12:0] write_address;
  reg [23:0] word_bytes;
  reg [15:0] crc;
  reg [7:0] received_crc_low;
  reg [31:0] idle_clocks;
  reg [7:0] header_byte;

  assign busy = (state != HEADER) || (header_index != 0);

  always @(*) begin
    case (header_index)
      2'd0: header_byte = 8'h52;  // R
      2'd1: header_byte = 8'h50;  // P
      2'd2: header_byte = 8'h53;  // S
      default: header_byte = 8'h4d;  // M
    endcase
  end

  function [15:0] next_crc;
    input [15:0] previous;
    input [7:0] data;
    integer bit_number;
    reg [15:0] value;
    begin
      value = previous ^ {data, 8'b0};
      for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1) begin
        if (value[15]) value = (value << 1) ^ 16'h1021;
        else value = value << 1;
      end
      next_crc = value;
    end
  endfunction

  always @(posedge clk) begin
    if (!reset && receive_enabled && rx_valid && state == PAYLOAD && byte_index == 3)
      words[write_address] <= {rx_data, word_bytes};
    read_data <= words[read_address];
  end

  always @(posedge clk) begin
    if (reset || !busy || rx_valid) idle_clocks <= 0;
    else idle_clocks <= idle_clocks + 1'b1;
  end

  always @(posedge clk) begin
    if (reset) begin
      state <= HEADER;
      header_index <= 0;
      ready <= 0;
      response_valid <= 0;
      response <= 0;
    end else begin
      response_valid <= 0;
      if (!receive_enabled || (busy && !rx_valid && idle_clocks == CLK_HZ - 1)) begin
        if (state != HEADER) begin
          response_valid <= 1;
          response <= NAK;
        end
        state <= HEADER;
        header_index <= 0;
      end else if (rx_valid) begin
        case (state)
          HEADER: begin
            if (rx_data != header_byte)
              header_index <= (rx_data == 8'h52) ? 2'd1 : 2'd0;
            else if (header_index == 3) begin
              state <= PAYLOAD;
              header_index <= 0;
              write_address <= 0;
              byte_index <= 0;
              crc <= 16'hffff;
              ready <= 0;
            end else header_index <= header_index + 1'b1;
          end
          PAYLOAD: begin
            crc <= next_crc(crc, rx_data);
            byte_index <= byte_index + 1'b1;
            case (byte_index)
              2'd0: word_bytes[7:0] <= rx_data;
              2'd1: word_bytes[15:8] <= rx_data;
              2'd2: word_bytes[23:16] <= rx_data;
              2'd3: begin
                if (write_address == LAST_WORD) state <= CRC_LOW;
                else write_address <= write_address + 1'b1;
              end
            endcase
          end
          CRC_LOW: begin
            received_crc_low <= rx_data;
            state <= CRC_HIGH;
          end
          CRC_HIGH: begin
            ready <= ({rx_data, received_crc_low} == crc);
            response <= ({rx_data, received_crc_low} == crc) ? ACK : NAK;
            response_valid <= 1;
            state <= HEADER;
          end
        endcase
      end
    end
  end
endmodule
