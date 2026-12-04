#!/usr/bin/env python3
"""Send the trained classifier to the board over its shared serial port."""

import argparse
from binascii import crc_hqx
from pathlib import Path
from struct import pack

import torch

from classifier import MODELS, board_parameters, latest_checkpoint


def model_packet(checkpoint):
    # Four banks of weights, four banks of biases, then the three convolution shifts.
    payload = pack("<4806i", *board_parameters(checkpoint))
    return b"RPSM" + payload + pack("<H", crc_hqx(payload, 0xffff))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", help="board serial device, for example /dev/ttyUSB0")
    parser.add_argument("--model", type=Path, help="checkpoint path (default: highest-numbered checkpoint)")
    args = parser.parse_args()

    model = args.model or latest_checkpoint(MODELS)
    if model is None:
        parser.error("No numbered checkpoint found. Run train.py or pass --model.")

    import serial

    packet = model_packet(torch.load(model, map_location="cpu", weights_only=True))
    try:
        with serial.Serial(args.port, 115200, timeout=3, write_timeout=5, exclusive=True) as port:
            port.reset_input_buffer()
            port.write(packet)
            port.flush()
            reply = port.read(1)
    except serial.SerialException as error:
        parser.exit(1, f"Could not send the model on {args.port}: {error}\n")
    if reply == b"\x15":
        parser.exit(1, "The board rejected the model. Check the serial link and retry.\n")
    if reply != b"\x06":
        parser.exit(1, "The board did not acknowledge the model. Check the connection and retry.\n")
    print(f"Loaded {model} on {args.port}")


if __name__ == "__main__":
    main()
