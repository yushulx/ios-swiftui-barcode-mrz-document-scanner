"""Regenerate the two article bar charts from results/summary.json.

Keeps the original ECharts-style SVG geometry (941 x 400, same colors, fonts
and category order) so the article layout does not shift.

Usage:
    python3 make_charts.py --images-dir /path/to/codepool/img/2021/pdf417_benchmark
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path

ENGINES = [("Dynamsoft", "dynamsoft"), ("MLKit", "mlkit"),
           ("ZXingCPP", "zxingcpp"), ("AppleVision", "vision")]
X_CENTERS = [188.2, 376.4, 564.6, 752.8]
BAR_LEFT = [123.271, 311.471, 499.671, 687.871]
BAR_W = 129.858
BASE_Y = 330.0
PLOT_H = 270.0
FONT = "font-size:12px;font-family:Microsoft YaHei;"
LABEL_FONT = "font: normal normal 12px Microsoft YaHei"


def svg_header() -> str:
    return ('<svg width="941" height="400" xmlns="http://www.w3.org/2000/svg" '
            'xmlns:xlink="http://www.w3.org/1999/xlink" version="1.1" '
            'baseProfile="full" viewBox="0 0 941 400">\n'
            '<rect width="941" height="400" x="0" y="0" id="0" fill="none"></rect>\n')


def grid(ymax: float, steps: int) -> str:
    out = []
    for i in range(steps + 1):
        y = BASE_Y + 0.5 - PLOT_H * i / steps
        out.append(f'<path d="M94.1 {y}L846.9 {y}" fill="none" stroke="#E0E6F1"></path>')
    out.append('<path d="M94.1 330.5L846.9 330.5" fill="none" stroke="#6E7079" stroke-linecap="round"></path>')
    for x in (94.5, 282.5, 470.5, 658.5, 847.5):
        out.append(f'<path d="M{x} 330L{x} 335" fill="none" stroke="#6E7079"></path>')
    for i in range(steps + 1):
        y = BASE_Y - PLOT_H * i / steps
        v = ymax * i / steps
        label = f"{v:g}"
        out.append(f'<text dominant-baseline="central" text-anchor="end" style="{FONT}" '
                   f'transform="translate(86.1 {y:g})" fill="#6E7079">{label}</text>')
    for (name, _), x in zip(ENGINES, X_CENTERS):
        out.append(f'<text dominant-baseline="central" text-anchor="middle" style="{FONT}" '
                   f'y="6" transform="translate({x} 338)" fill="#6E7079">{name}</text>')
    return "\n".join(out) + "\n"


def bars(values: list[float], ymax: float, labels: list[str], title: str) -> str:
    out = []
    for i, (v, label) in enumerate(zip(values, labels)):
        h = v / ymax * PLOT_H
        color = "#5470c6" if i < 3 else "rgb(84,112,198)"
        out.append(f'<path d="M{BAR_LEFT[i]} 330l{BAR_W} 0l0 -{h:g}l-{BAR_W} 0Z" fill="{color}"></path>')
    for i, (label, v) in enumerate(zip(labels, values)):
        h = v / ymax * PLOT_H
        xoff = -len(label) * 3.45
        out.append(f'<text dominant-baseline="central" text-anchor="start" style="{LABEL_FONT}" '
                   f'x="{xoff:.4f}" y="-6" transform="translate({X_CENTERS[i]} {BASE_Y - h - 5:g})" '
                   f'fill="#333" stroke="rgb(255,255,255)" stroke-width="2" paint-order="stroke" '
                   f'stroke-miterlimit="2">{label}</text>')
    out.append('<path d="M-65.0205 -5l130.041 0l0 28l-130.041 0Z" transform="translate(470.5 5)" '
               'fill="rgb(0,0,0)" fill-opacity="0" stroke="#ccc" stroke-width="0"></path>')
    out.append(f'<text dominant-baseline="central" text-anchor="middle" '
               f'style="font-size:18px;font-family:Microsoft YaHei;font-weight:bold;" '
               f'xml:space="preserve" y="9" transform="translate(470.5 5)" '
               f'fill="#464646">{title}</text>')
    return "\n".join(out) + "\n"


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--images-dir", required=True)
    ap.add_argument("--summary", default="results/summary.json")
    args = ap.parse_args()

    here = Path(__file__).resolve().parent
    summary = json.loads((here / args.summary).read_text())
    engines = summary["engines"]
    out_dir = Path(args.images_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    rates = [engines[key]["reading_rate_pct"] for _, key in ENGINES]
    rate_labels = [f"{v:.2f}%" for v in rates]
    rate_svg = svg_header() + grid(100, 5) + bars(rates, 100, rate_labels, "Reading Rate") + "</svg>\n"
    (out_dir / "reading_rate_barcodes.svg").write_text(rate_svg)

    times = [engines[key]["avg_time_ms"] for _, key in ENGINES]
    ymax = max(700.0, math.ceil(max(times) / 100) * 100)
    time_labels = [f"{v:.2f}ms" for v in times]
    time_svg = svg_header() + grid(ymax, 7) + bars(times, ymax, time_labels, "Average Time") + "</svg>\n"
    (out_dir / "average_time.svg").write_text(time_svg)

    print(f"writing rate -> {out_dir / 'reading_rate_barcodes.svg'}: {rate_labels}")
    print(f"writing time -> {out_dir / 'average_time.svg'}: {time_labels} (axis max {ymax:g})")


if __name__ == "__main__":
    main()
