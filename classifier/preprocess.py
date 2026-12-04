"""Create one 64x64 grayscale training image for each annotated hand."""

from math import ceil, floor
from pathlib import Path
from tempfile import TemporaryDirectory

from PIL import Image

DATA = Path(__file__).resolve().parent / "data" / "pretrain"
CLASSES = {0: "rock", 1: "paper", 2: "scissors"}
SIZE = 64


def crop_hand(image, box):
    width, height = image.size
    center_x, center_y, box_width, box_height = box
    margin = 0.05 * max(box_width * width, box_height * height)
    left = max(0, floor((center_x - box_width / 2) * width - margin))
    top = max(0, floor((center_y - box_height / 2) * height - margin))
    right = min(width, ceil((center_x + box_width / 2) * width + margin))
    bottom = min(height, ceil((center_y + box_height / 2) * height + margin))
    if right <= left or bottom <= top:
        raise ValueError(f"Bounding box has no visible area: {box}")

    side = max(SIZE, right - left, bottom - top)
    # Move the centered square just far enough to contain the padded box.
    x = min(left, max(right - side, (width - side) // 2))
    y = min(top, max(bottom - side, (height - side) // 2))
    # Pillow fills any portion beyond a short image edge with black.
    return image.crop((x, y, x + side, y + side)).resize(
        (SIZE, SIZE), Image.Resampling.LANCZOS
    )


def main():
    raw = DATA / "raw"
    output = DATA / "preprocessed"
    count = 0
    with TemporaryDirectory(dir=DATA) as directory:
        staged = Path(directory)
        for dataset, prefix in ((raw, ""), (raw / "hagrid", "hagrid_")):
            for split in ("train", "val", "test"):
                labels = dataset / "labels" / split
                if not labels.is_dir():
                    continue
                for gesture in CLASSES.values():
                    (staged / split / gesture).mkdir(parents=True, exist_ok=True)
                for label in sorted(labels.glob("*.txt")):
                    with Image.open(dataset / "images" / split / f"{label.stem}.jpg") as source:
                        image = source.convert("L")
                    for index, line in enumerate(label.read_text().splitlines(), 1):
                        class_id, *box = line.split()
                        crop = crop_hand(image, tuple(map(float, box)))
                        name = f"{prefix}{label.stem}_{index}.png"
                        crop.save(staged / split / CLASSES[int(class_id)] / name)
                        count += 1

        for folder in staged.glob("*/*"):
            target = output / folder.relative_to(staged)
            target.mkdir(parents=True, exist_ok=True)
            for image in folder.iterdir():
                image.replace(target / image.name)
    print(f"Wrote {count} hand crops to {output}")


if __name__ == "__main__":
    main()
