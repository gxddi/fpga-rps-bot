
A button press asks the laptop for a 64x64 grayscale picture over UART.
main.c must already be running on the laptop; Verilog sends 'S' to trigger it.
The reply is 0xA5, 0x5A, then 4096 pixels, stored in the existing image RAM.

# UART wiring

- Plug the CP2102 USB adapter into the laptop; power the DE1-SoC separately.
- Adapter TXD → DE1-SoC JP1 pin 1 (`GPIO_0[0]`, FPGA receive).
- Adapter RXD → DE1-SoC JP1 pin 2 (`GPIO_0[1]`, FPGA transmit).
- Adapter GND → DE1-SoC JP1 pin 12 (ground).
- Use 3.3 V signal levels; leave adapter 3.3 V, 5 V, and handshake pins unconnected.

# Classifier

Set up and activate the classifier environment from the repository root.

```sh
python3 -m venv project/classifier/.venv
source project/classifier/.venv/bin/activate
python -m pip install --index-url https://download.pytorch.org/whl/cpu torch
python -m pip install -r project/classifier/requirements.txt
```

```sh
python project/classifier/preprocess.py
python project/classifier/train.py pretrain
```

Both training modes simulate the board's fixed-point arithmetic during training and validation. Matplotlib opens a local live loss plot in your browser. Press Ctrl+C after at least one epoch to save the next numbered checkpoint and its loss history. The trainer selects the highest fixed-point validation accuracy, using lower loss to break ties.

Pretraining starts from fresh weights and combines the Roboflow and HaGRID crops in `data/pretrain/`. It recalibrates activation scales on a sample of training images at the start of each epoch and saves the scales used by the selected checkpoint. The `val` split is for model selection, and the HaGRID `test` split is reserved for final evaluation. The [HaGRID dataset note](../classifier/data/pretrain/raw/hagrid/README.md) records the source, class mapping, and participant split.

For a headless Intel Arc run with an XPU build of PyTorch, use `python project/classifier/train.py pretrain --device xpu --no-plot --epochs 150`. Each epoch's validation still runs with the CPU fixed-point reference.

Run `python project/classifier/webcam.py` to test the highest-numbered checkpoint and record training examples. The enlarged grayscale view shows the actual 64×64 input. Keep your whole hand inside the guide. Press R for rock, P for paper, or S for scissors to label the pose you showed. Each keypress saves the crop under `data/posttrain/` and updates the on-screen counts and prediction score. The webcam uses existing counts to keep each gesture near 80% training, 10% validation, and 10% test across launches.

For a fresh dataset, save 10 crops of each gesture to populate all three splits. Run `python project/classifier/train.py posttrain` for quantization-aware fine-tuning from the highest-numbered checkpoint. It keeps the starting checkpoint's activation scales and reports fixed-point accuracy on `test` after saving. Running `train.py` without an argument prompts for the mode.

To fine-tune from a specific checkpoint, pass its path with `--model`.

```sh
python project/classifier/train.py posttrain --model project/classifier/models/rps-v1.pt
```

Upload the checkpoint after resetting the board and before starting the camera program. The launcher uses the classifier environment and defaults to the highest-numbered checkpoint. It uses `/dev/ttyUSB0`, the same serial device as the camera program.

```sh
bash project/scripts/send_model.sh
```

To upload a specific checkpoint, pass its path with `--model`.

```sh
bash project/scripts/send_model.sh --model project/classifier/models/rps-v1.pt
```

LEDR[3] lights after the board accepts the model. The loader uses the camera's serial port, so close the camera program before uploading another checkpoint. A board reset clears the loaded model.

# Resources

### Robojax CP2102 USB to TTL (UART)
https://robojax.com/product_view.php?id=176&lang=id

### DE1-SoC Manual
http://de1-soc.terasic.com.tw

[JP1 pinout schematic, page 12](https://people.ece.cornell.edu/land/courses/ece5760/DE1_SOC/DE1-SoC%20schematic.pdf#page=12)
