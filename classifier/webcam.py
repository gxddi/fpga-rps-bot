"""Test the newest checkpoint on webcam 0 and save labeled crops with R/P/S."""

from uuid import uuid4

import cv2
import torch

from classifier import (
    CLASSES, MODELS, POSTTRAIN_DATA, board_parameters, board_scores, latest_checkpoint,
)

SPLIT_WEIGHTS = {"train": 8, "val": 1, "test": 1}


def save_crop(gray, label):
    folders = {split: POSTTRAIN_DATA / split / label for split in SPLIT_WEIGHTS}
    counts = {split: sum(1 for _ in folder.glob("*.png")) for split, folder in folders.items()}
    next_total = sum(counts.values()) + 1
    weight_total = sum(SPLIT_WEIGHTS.values())
    split = max(folders, key=lambda name: SPLIT_WEIGHTS[name] * next_total - counts[name] * weight_total)
    folder = folders[split]
    folder.mkdir(parents=True, exist_ok=True)
    encoded, buffer = cv2.imencode(".png", gray)
    if not encoded:
        raise OSError("Could not encode the grayscale crop")
    path = folder / f"{uuid4().hex}.png"
    temporary = path.with_suffix(".tmp")
    temporary.write_bytes(buffer.tobytes())
    temporary.replace(path)


def main():
    checkpoint = latest_checkpoint(MODELS)
    if checkpoint is None:
        raise SystemExit("No numbered checkpoint found. Run train.py first.")

    torch.set_num_threads(2)
    model = torch.load(checkpoint, map_location="cpu", weights_only=True)
    words = torch.tensor(board_parameters(model), dtype=torch.float64)
    camera = cv2.VideoCapture(0)
    window = f"Rock, paper, scissors — {checkpoint.stem}"
    labels = dict(zip(map(ord, "rps"), CLASSES))
    counts = dict.fromkeys(CLASSES, 0)
    correct = total = 0
    try:
        if not camera.isOpened():
            raise SystemExit("Could not open webcam 0.")
        while True:
            ok, frame = camera.read()
            if not ok:
                raise SystemExit("Could not read a webcam frame.")

            height, width = frame.shape[:2]
            side = min(height, width)
            x, y = (width - side) // 2, (height - side) // 2
            crop = cv2.cvtColor(frame[y:y + side, x:x + side], cv2.COLOR_BGR2GRAY)
            gray = cv2.resize(crop, (64, 64), interpolation=cv2.INTER_NEAREST)
            image = torch.from_numpy(gray).reshape(1, 1, 64, 64).float().div_(255)
            with torch.inference_mode():
                gesture = CLASSES[board_scores(image, words).argmax(1).item()]

            cv2.rectangle(frame, (x, y), (x + side - 1, y + side - 1), (80, 230, 80), 2)
            cv2.putText(frame, f"Saw {gesture}   score {correct}/{total}", (12, 28),
                        cv2.FONT_HERSHEY_SIMPLEX, 0.75, (80, 230, 80), 2)
            saved = "   ".join(f"{name.capitalize()} {number}" for name, number in counts.items())
            cv2.putText(frame, saved, (12, 54), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (80, 230, 80), 2)
            cv2.putText(frame, "R/P/S: save the pose shown   Q: quit", (12, height - 12),
                        cv2.FONT_HERSHEY_SIMPLEX, 0.52, (80, 230, 80), 1)
            pixels = cv2.resize(gray, (height, height), interpolation=cv2.INTER_NEAREST)
            cv2.imshow(window, cv2.hconcat([frame, cv2.cvtColor(pixels, cv2.COLOR_GRAY2BGR)]))
            key = cv2.waitKey(1) & 0xff
            if key == ord("q") or cv2.getWindowProperty(window, cv2.WND_PROP_VISIBLE) < 1:
                break
            if key in labels:
                label = labels[key]
                try:
                    save_crop(gray, label)
                except (OSError, cv2.error) as error:
                    print(f"Could not save {label}: {error}", flush=True)
                    continue
                counts[label] += 1
                total += 1
                correct += gesture == label
    finally:
        camera.release()
        cv2.destroyAllWindows()
    if total:
        print(f"Webcam score: {correct}/{total} ({correct / total:.1%})")
        print(f"Saved crops to {POSTTRAIN_DATA}")


if __name__ == "__main__":
    main()
