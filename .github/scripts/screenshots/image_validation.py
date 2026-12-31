"""Validate original PNG screenshots without modifying their contents."""

import io
from dataclasses import dataclass

from PIL import Image

from devices import Display

@dataclass(frozen=True)
class Metrics:
    size: tuple[int, int]
    peak: float
    mean: float


def image_metrics(data: bytes) -> Metrics:
    with Image.open(io.BytesIO(data)) as image:
        if image.format != "PNG":
            raise ValueError("Screenshot is not a PNG")
        image.load()
        sample = image.convert("RGB").resize((80, 80), Image.Resampling.NEAREST)
        histogram = sample.histogram()
        peak = max(
            i for i in range(256)
            if histogram[i] or histogram[i + 256] or histogram[i + 512]
        ) / 255
        mean = sum((i % 256) * n for i, n in enumerate(histogram)) / (255 * 80 * 80 * 3)
        return Metrics(image.size, peak, mean)


def validate(data: bytes, display: Display, orientation: str, light: Metrics | None = None) -> Metrics:
    metrics = image_metrics(data)
    w, h = metrics.size
    print(f"{display.folder} {orientation}: {w}x{h}, peak={metrics.peak:.3f}, mean={metrics.mean:.3f}", flush=True)
    if tuple(sorted(metrics.size)) != display.size:
        raise ValueError(f"Expected display size {display.size}, got {metrics.size}")
    if (orientation == "portrait" and w >= h) or (orientation == "landscape" and w <= h):
        raise ValueError(f"Screenshot is not {orientation}")
    if metrics.peak <= 0.08:
        raise ValueError("Inactive/black display")
    if light is not None and light.mean <= metrics.mean + 0.1:
        raise ValueError("Dark appearance did not change sufficiently")
    return metrics
