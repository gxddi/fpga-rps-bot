"""The 64x64 grayscale rock, paper, scissors classifier."""

from math import floor, log2
from pathlib import Path

import torch
from torch import nn
from torch.nn import functional as F

DIRECTORY = Path(__file__).resolve().parent
MODELS = DIRECTORY / "models"
PRETRAIN_DATA = DIRECTORY / "data" / "pretrain"
POSTTRAIN_DATA = DIRECTORY / "data" / "posttrain"
CAPTURE_SPLITS = ("train", "val", "test")
CLASSES = ("rock", "paper", "scissors")
MODEL_LAYERS = ("blocks.0.0", "blocks.1.0", "blocks.2.0", "linear")


class rps_gesture_cnn(nn.Module):
    """Accept [batch, 1, 64, 64] pixels scaled to [0, 1]."""

    def __init__(self):
        super().__init__()
        self.blocks = nn.ModuleList([
            nn.Sequential(nn.Conv2d(1, 8, 3, padding=1), nn.ReLU(), nn.MaxPool2d(2)),
            nn.Sequential(nn.Conv2d(8, 16, 3, padding=1), nn.ReLU(), nn.MaxPool2d(2)),
            nn.Sequential(nn.Conv2d(16, 24, 3, padding=1), nn.ReLU(), nn.MaxPool2d(2)),
        ])
        self.linear = nn.Linear(24, len(CLASSES))

    def forward(self, image):
        for block in self.blocks:
            image = block(image)
        return self.linear(image.mean(dim=(-2, -1)))

    @torch.no_grad()
    def activation_scales(self, images):
        scales = []
        for block in self.blocks:
            images = block(images)
            scales.append(max(images.amax().item() / 255, 1e-6))
        return scales


def class_images(directory):
    return [sorted((directory / name).glob("*.png")) for name in CLASSES]


def load_images(paths_by_class, device):
    from PIL import Image

    images, labels = [], []
    for label, paths in enumerate(paths_by_class):
        for path in paths:
            with Image.open(path) as image:
                pixels = torch.frombuffer(bytearray(image.tobytes()), dtype=torch.uint8)
            images.append(pixels.reshape(1, 64, 64))
            labels.append(label)
    return (
        torch.stack(images).to(device=device, dtype=torch.float32).div_(255),
        torch.tensor(labels, device=device),
    )


def load_split(split, device):
    return load_images(class_images(PRETRAIN_DATA / "preprocessed" / split), device)


def model_version(path):
    version = path.name.split(".", 1)[0].removeprefix("rps-v")
    return int(version) if version.isdecimal() else 0


def latest_checkpoint(directory):
    checkpoints = (path for path in directory.glob("rps-v*.pt")
                   if path.is_file() and path.stem.removeprefix("rps-v").isdecimal())
    return max(checkpoints, key=model_version, default=None)


def _scaled_layers(state, activation_scales):
    scales = [1 / 255, *activation_scales]
    for index, name in enumerate(MODEL_LAYERS):
        input_scale = scales[index]
        output_scale = scales[min(index + 1, 3)]
        weight = state[f"{name}.weight"].to(device="cpu", dtype=torch.float64) * (input_scale / output_scale)
        bias = state[f"{name}.bias"].to(device="cpu", dtype=torch.float64) / output_scale
        peak = weight.detach().abs().max().item()
        shift = min(16, max(0, floor(log2(127 / peak)))) if peak else 16
        multiplier = 2 ** shift
        yield weight * multiplier, bias * multiplier, shift


def board_parameters(checkpoint):
    """Pack the weights, biases, and convolution shifts in board address order."""
    weights, biases, shifts = [], [], []
    for weight, bias, shift in _scaled_layers(checkpoint["state_dict"], checkpoint["activation_scales"]):
        weights.extend(weight.round().clamp(-127, 127).int().flatten().tolist())
        biases.extend(bias.round().int().tolist())
        shifts.append(shift)
    return [*weights, *biases, *shifts[:3]]


def _fixed_point_scores(image, layers, floor_value):
    values = (image.to(layers[0][0].dtype) * 255).round()
    for weight, bias, shift in layers[:-1]:
        values = F.conv2d(values, weight, bias, padding=1)
        scaled = floor_value(values / 2 ** shift).clamp(0, 255)
        values = F.max_pool2d(scaled, 2)
    pooled = floor_value(values.mean((-1, -2)))
    weight, bias, _ = layers[-1]
    return F.linear(pooled, weight, bias)


def board_scores(image, words):
    """Run the board's fixed-point forward pass on [batch, 1, 64, 64] images."""
    layers = []
    for i, (inputs, outputs, weight_start, bias_start) in enumerate(
        ((1, 8, 0, 4752), (8, 16, 72, 4760), (16, 24, 1224, 4776))
    ):
        weights = words[weight_start:weight_start + 9 * inputs * outputs]
        layers.append((weights.reshape(outputs, inputs, 3, 3),
                       words[bias_start:bias_start + outputs], int(words[4803 + i])))
    layers.append((words[4680:4752].reshape(3, 24), words[4800:4803], 0))
    return _fixed_point_scores(image, layers, torch.floor)


def _straight_through(value, rounded):
    # Keep the rounded value in the forward pass and use an identity gradient.
    return rounded.detach() + (value - value.detach())


def quantization_aware_scores(model, image, activation_scales):
    """Run the board's arithmetic with gradients for the floating-point parameters."""
    on_arc = image.device.type == "xpu"
    dtype = torch.float32 if on_arc else torch.float64
    layers = []
    for weight, bias, shift in _scaled_layers(model.state_dict(keep_vars=True), activation_scales):
        weight = _straight_through(weight, weight.round()).clamp(-127, 127)
        bias = _straight_through(bias, bias.round().int().double())
        if on_arc:
            # Float32 exactly represents integers through 2**24, including every partial sum.
            largest_sum = bias.detach().abs().max().item() + weight[0].numel() * 255 * 127
            if largest_sum > 2 ** 24:
                raise ValueError("The fixed-point sum exceeds exact float32 range. Use --device cpu.")
        layers.append((weight.to(device=image.device, dtype=dtype),
                       bias.to(device=image.device, dtype=dtype), shift))

    scores = _fixed_point_scores(image, layers, lambda value: _straight_through(value, value.floor()))
    # Convert the signed integer scores back to logit units for cross-entropy.
    return scores * (activation_scales[-1] / 2 ** layers[-1][2])
