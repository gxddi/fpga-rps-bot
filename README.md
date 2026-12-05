![Grayscale rock-paper-scissors training samples and a cropped gameplay frame](docs/rps-collage.webp)
# FPGA Rock-Paper-Scissors Bot

An ECE241 project that plays rock-paper-scissors on a DE1-SoC field-programmable gate array (FPGA). A Linux host captures a 64 × 64 grayscale webcam frame and sends it over a universal asynchronous receiver-transmitter (UART) link. The FPGA classifies the gesture, picks the move that beats its prediction, and shows the frame, moves, and score on the monitor.

- `rps/` implements fixed-point inference, the game logic, and the display in Verilog.
- `capture/` receives requests from the board and returns webcam frames using Video4Linux2 (V4L2).
- `classifier/` trains a three-layer convolutional neural network (CNN) in PyTorch and exports its weights to the board.

## Set up (Linux)

### Building

Requirements are Git, Quartus Prime with Cyclone V device support, a C compiler, Make, and Python 3 with `venv`. To play, connect a DE1-SoC, a monitor over Video Graphics Array (VGA), a webcam that supports streaming YUYV frames, and a 3.3 V serial adapter. See the [wiring notes](docs/notes.md#uart-wiring) for the board pinout.

```bash
git clone https://github.com/gxddi/fpga-rps-bot.git
cd fpga-rps-bot

bash scripts/build.sh
make -C capture

python3 -m venv classifier/.venv
source classifier/.venv/bin/activate
python -m pip install --index-url https://download.pytorch.org/whl/cpu torch
python -m pip install -r classifier/requirements.txt
```

### Guide

1. Program the board with `build/quartus/output_files/rps.sof` using Quartus Programmer.
2. Press `KEY0` to reset the board. Run `bash scripts/send_model.sh` to load the latest bundled checkpoint over `/dev/ttyUSB0`.
3. Run `./capture/camera_capture` on the host. Press `KEY1` on the board to start a round and show a gesture when prompted.
4. After the bot shows its move, press `KEY2` if you won or `KEY3` if the bot won. Press `KEY1` when prompted to play again.

To collect new training examples or fine-tune the network, see the [classifier notes](docs/notes.md#classifier). Run the commands from the parent `ece241` checkout or drop the leading `project/` from paths when working in this standalone checkout.

## Motivations

The project explores what it takes to run a vision classifier on an FPGA, from training with simulated fixed-point arithmetic to implementing inference, serial communication, and the game display in Verilog.

## Contributions

The training data combines webcam captures with [Roboflow Rock Paper Scissors](classifier/data/pretrain/raw/README.md) and [HaGRID](classifier/data/pretrain/raw/hagrid/README.md). The dataset notes record the source credits, licenses, and preprocessing.

### AI Contributions

- Helped document setup and gameplay and assemble the README collage.

---

#### Made with 🧠
