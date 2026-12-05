![Grayscale rock-paper-scissors training samples and a cropped gameplay frame](docs/rps-collage.webp)

# FPGA Rock-Paper-Scissors Bot

This ECE241 project plays rock-paper-scissors on a DE1-SoC field-programmable gate array (FPGA).

A Linux computer captures a webcam frame and sends a 64 × 64 grayscale crop over a universal asynchronous receiver-transmitter (UART) link. The FPGA classifies the gesture in under 100 ms; it then picks the move that beats its prediction and shows the frame, moves, and scores on the monitor.

The FPGA runs all inference for the convolutional neural network (CNN) using fixed-point arithmetic. The linux computer then quantizes the model before uploading it to the board via the UART.

## Motivations

The project explores what it takes to run neural networks on FPGAs and how inference can run on different architectures.

## Contributions

The classifier is pretrained on two publicly available datasets, [Roboflow Rock Paper Scissors](classifier/data/pretrain/raw/README.md) and [HaGRID](classifier/data/pretrain/raw/hagrid/README.md), and fine-tuned on webcam images captured by the authors.
See the [DE1-SoC User Manual](docs/DE1-SoC_User_manual_revf.pdf).

---

#### Made with 🧠
