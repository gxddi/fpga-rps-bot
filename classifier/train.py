"""Train with fixed-point simulation until Ctrl+C and plot the loss live."""

import argparse
import json
import math
import signal
from functools import partial
from importlib.util import find_spec
from itertools import count
from multiprocessing import get_context
from pathlib import Path

import torch
from torch import nn
from torch.nn import functional as F

from classifier import (
    CAPTURE_SPLITS, CLASSES, MODELS, POSTTRAIN_DATA, board_parameters, board_scores,
    class_images, latest_checkpoint, load_images, load_split, model_version, quantization_aware_scores,
    rps_gesture_cnn,
)


def show_loss(history_path):
    signal.signal(signal.SIGINT, signal.SIG_IGN)

    import matplotlib

    matplotlib.use("WebAgg")
    matplotlib.rcParams["webagg.address"] = "127.0.0.1"
    matplotlib.rcParams["webagg.open_in_browser"] = True
    from matplotlib import pyplot as plt
    from matplotlib.animation import FuncAnimation

    figure, axes = plt.subplots()
    train_line, = axes.plot([], [], marker=".", label="Training")
    val_line, = axes.plot([], [], marker=".", label="Validation")
    axes.set(xlabel="Epoch", ylabel="Cross-entropy loss", title="Rock, paper, scissors")
    axes.legend()

    def update(_):
        rows = [
            json.loads(line)
            for line in history_path.read_text().splitlines(keepends=True)
            if line.endswith("\n")
        ]
        epochs = [row["epoch"] for row in rows]
        train_line.set_data(epochs, [row["train_loss"] for row in rows])
        val_line.set_data(epochs, [row["val_loss"] for row in rows])
        axes.relim()
        axes.autoscale_view()

    animation = FuncAnimation(figure, update, interval=500, cache_frame_data=False)
    plt.show()


def augment(images):
    if torch.rand((), device=images.device) < 0.5:
        images = images.flip(-1)
    variation = 2 * torch.rand(len(images), 6, device=images.device) - 1
    angle, zoom, dx, dy, contrast, brightness = variation.unbind(1)
    angle = angle * math.radians(11.25)
    zoom = 1 + 0.14 * zoom
    sine, cosine = angle.sin() * zoom, angle.cos() * zoom
    affine = torch.stack((cosine, -sine, dx * 0.12, sine, cosine, dy * 0.12), dim=1)
    grid = F.affine_grid(affine.reshape(-1, 2, 3), images.shape, align_corners=False)
    images = F.grid_sample(images, grid, padding_mode="reflection", align_corners=False)
    gain = 1 + 0.19 * contrast[:, None, None, None]
    offset = 0.075 * brightness[:, None, None, None]
    return (gain * images + offset).clamp_(0, 1)


def posttrain_images():
    captures = {split: class_images(POSTTRAIN_DATA / split) for split in CAPTURE_SPLITS}
    missing = [f"{split}/{label}" for split, paths in captures.items()
               for label, files in zip(CLASSES, paths) if not files]
    if missing:
        raise SystemExit(f"Missing webcam captures in data/posttrain: {', '.join(missing)}. "
                         "Record more examples of the missing gestures with webcam.py.")
    return captures


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = ("pretrain", "posttrain")
    parser.add_argument("mode", choices=modes, nargs="?")
    parser.add_argument("--model", type=Path, help="starting checkpoint for posttrain (default: latest)")
    parser.add_argument("--device", choices=("cpu", "xpu"), default="cpu",
                        help="training device (default: cpu)")
    parser.add_argument("--epochs", type=int, help="save after this many epochs")
    parser.add_argument("--no-plot", action="store_true", help="train without opening the live plot")
    args = parser.parse_args()
    mode = args.mode
    if mode is None:
        try:
            mode = input("Mode (pretrain/posttrain) [pretrain]: ").strip().lower() or "pretrain"
        except (EOFError, KeyboardInterrupt):
            parser.exit(1, "\nPass pretrain or posttrain as an argument to choose a mode.\n")
        if mode not in modes:
            parser.error("enter pretrain or posttrain")
    fine_tune = mode == "posttrain"
    if args.model is not None and not fine_tune:
        parser.error("--model is available in posttrain mode")
    if args.epochs is not None and args.epochs < 1:
        parser.error("--epochs must be at least 1")
    if args.device == "xpu" and not torch.xpu.is_available():
        parser.error("--device xpu requires an available Intel GPU and an XPU build of PyTorch")

    if not args.no_plot and (find_spec("matplotlib") is None or find_spec("tornado") is None):
        raise SystemExit("The active Python environment needs Matplotlib and Tornado.")

    torch.manual_seed(241)
    device = torch.device(args.device)
    name = torch.xpu.get_device_name(device) if device.type == "xpu" else "CPU"
    print(f"Training on {name} with fixed-point simulation.", flush=True)

    model = rps_gesture_cnn()
    if fine_tune:
        captures = posttrain_images()
        base = args.model or latest_checkpoint(MODELS)
        if base is None:
            parser.error("No starting checkpoint found. Run pretrain or pass --model.")
        checkpoint = torch.load(base, map_location="cpu", weights_only=True)
        model.load_state_dict(checkpoint["state_dict"])
        activation_scales = checkpoint["activation_scales"]
        training, labels = load_images(captures["train"], device)
        validation, answers = load_images(captures["val"], "cpu")
        print(f"Quantization-aware fine-tuning of {base.name} on {len(labels)} captures. "
              f"Validating on {len(answers)} captures.", flush=True)
    else:
        training, labels = load_split("train", device)
        validation, answers = load_split("val", "cpu")
        calibration = training[torch.randperm(len(labels), device=device)[:256]]

    model.to(device)
    dtype = torch.float32 if device.type == "xpu" else torch.float64
    class_weights = torch.bincount(labels.cpu()).to(device=device, dtype=dtype).reciprocal()
    loss_fn = nn.CrossEntropyLoss(weight=class_weights)
    validation_loss_fn = nn.CrossEntropyLoss(weight=class_weights.cpu().double())
    optimizer = torch.optim.AdamW(model.parameters(), lr=0.00035 if fine_tune else 0.0035,
                                  weight_decay=0.002)
    scheduler = torch.optim.lr_scheduler.ReduceLROnPlateau(optimizer, patience=12,
                                                          min_lr=0.00002 if fine_tune else 0.0002)

    MODELS.mkdir(parents=True, exist_ok=True)
    version = max(map(model_version, MODELS.glob("rps-v*")), default=0) + 1
    output = MODELS / f"rps-v{version}.pt"
    history_path = output.with_suffix(".loss.jsonl")
    best_score, best_epoch, best_checkpoint = (-1, -float("inf")), 0, None

    with history_path.open("x") as history:
        plot = None if args.no_plot else get_context("spawn").Process(
            target=show_loss, args=(history_path,), daemon=True)
        try:
            if plot is not None:
                plot.start()
            print(f"Press Ctrl+C to save {output.name} and stop.", flush=True)
            for epoch in count(1):
                model.train()
                if not fine_tune:
                    # Refresh ranges as the model learns. Use the same scales for validation and export.
                    activation_scales = model.activation_scales(calibration)
                forward = partial(quantization_aware_scores, model, activation_scales=activation_scales)
                total_loss = class_weights.new_zeros(())
                order = torch.randperm(len(labels), device=device)
                for batch in order.split(64):
                    images, targets = augment(training[batch]), labels[batch]
                    optimizer.zero_grad()
                    loss = loss_fn(forward(images), targets)
                    loss.backward()
                    optimizer.step()
                    total_loss += loss.detach() * class_weights[targets].sum()

                model.eval()
                with torch.no_grad():
                    logits = torch.cat([forward(batch) for batch in validation.split(64)])
                    train_loss = float(total_loss / class_weights[labels].sum())
                    val_loss = validation_loss_fn(logits, answers).item()
                    correct = logits.argmax(1) == answers
                    val_accuracy = correct.float().mean().item()
                history.write(json.dumps({
                    "epoch": epoch, "train_loss": train_loss,
                    "val_loss": val_loss, "val_accuracy": val_accuracy,
                }) + "\n")
                history.flush()
                scheduler.step(val_loss)
                score = (val_accuracy, -val_loss)
                if score > best_score:
                    best_checkpoint = {
                        "state_dict": {key: value.detach().cpu().clone() for key, value in model.state_dict().items()},
                        "activation_scales": list(activation_scales),
                    }
                    best_score, best_epoch = score, epoch
                print(f"Epoch {epoch:3d}  train {train_loss:.4f}  "
                      f"val {val_loss:.4f}  fixed-point accuracy {val_accuracy:.1%}", flush=True)
                if epoch == args.epochs:
                    break
        except KeyboardInterrupt:
            pass
        finally:
            if plot is not None and plot.pid is not None:
                plot.terminate()
                plot.join()

    if best_checkpoint is None:
        print("Stopped before the first completed epoch.")
        return
    temporary = output.with_suffix(".tmp")
    torch.save(best_checkpoint, temporary)
    temporary.replace(output)
    print(f"\nSaved {output} (best epoch {best_epoch})\nLoss history: {history_path}", flush=True)
    if fine_tune:
        testing, expected = load_images(captures["test"], "cpu")
        words = torch.tensor(board_parameters(best_checkpoint), dtype=torch.float64)
        with torch.inference_mode():
            predictions = torch.cat([board_scores(batch, words).argmax(1)
                                     for batch in testing.split(64)])
        matches = (predictions == expected).sum().item()
        print(f"Fixed-point test accuracy: {matches}/{len(expected)} ({matches / len(expected):.1%})")


if __name__ == "__main__":
    main()
