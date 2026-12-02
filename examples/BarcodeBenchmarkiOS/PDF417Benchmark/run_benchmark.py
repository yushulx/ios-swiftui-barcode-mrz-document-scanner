"""Run the PDF417 corpus through the on-device iOS benchmark app.

The app (BarcodeBenchmark.xcworkspace) exposes POST /api/benchmark on port
8080. Each request carries one image as multipart/form-data and returns the
four SDK results as JSON::

    {"width":..,"height":..,
     "dynamsoft":{"count":..,"timeMs":..,"barcodes":[{"format":..,"text":..}]},
     "mlkit":{...}, "vision":{...}, "zxingcpp":{...}}

Reach the phone over USB with `iproxy 8080 8080 <UDID>` (libimobiledevice) or
use the phone's Wi-Fi address shown in the app UI.

Usage:
    python3 run_benchmark.py --host 127.0.0.1 --port 8080 \
        --dataset dataset --output results
    python3 run_benchmark.py --score-only          # recompute from saved JSON
"""
from __future__ import annotations

import argparse
import json
import re
import ssl
import sys
import time
import urllib.request
import uuid
from collections import Counter
from pathlib import Path

ENGINES = ("dynamsoft", "mlkit", "vision", "zxingcpp")
ENGINE_LABELS = {
    "dynamsoft": "Dynamsoft Barcode Reader",
    "mlkit": "Google ML Kit",
    "vision": "Apple Vision",
    "zxingcpp": "ZXing-CPP",
}
IMAGE_RE = re.compile(r"\.(jpg|jpeg|png|bmp|tif|tiff)$", re.I)


def normalize(text: str) -> str:
    """Strip whitespace/control bytes; PDF417 payloads on licenses often contain tabs."""
    return "".join(re.sub(r"[\x00-\x1f\x7f-\x9f]", "", text).split()).upper()


def is_pdf417(fmt: str) -> bool:
    key = re.sub(r"[^A-Z0-9]", "", fmt.upper())
    return key in {"PDF417", "PDF_417"} or key.startswith("PDF417")


def post_image(host: str, port: int, path: Path, timeout: int = 180,
               dbr_profile: str | None = None,
               image_input: str | None = None) -> dict:
    boundary = "----pdf417bench" + uuid.uuid4().hex
    payload = path.read_bytes()
    parts = [
        f"--{boundary}\r\n".encode(),
        f'Content-Disposition: form-data; name="file"; filename="{path.name}"\r\n'.encode(),
        f"Content-Type: image/jpeg\r\n\r\n".encode(),
        payload,
        f"\r\n--{boundary}\r\n".encode(),
        b'Content-Disposition: form-data; name="fileType"\r\n\r\nimage\r\n',
        f"\r\n--{boundary}\r\n".encode(),
        # Explicit opt-in: without this field the app scans ALL barcode formats.
        b'Content-Disposition: form-data; name="benchmarkMode"\r\n\r\npdf417\r\n',
    ]
    if dbr_profile:
        # Selects a Dynamsoft runtime profile inside the app. Any resizing it
        # implies happens on the phone and is charged to the reported timeMs.
        parts += [
            f"\r\n--{boundary}\r\n".encode(),
            b'Content-Disposition: form-data; name="dbrProfile"\r\n\r\n'
            + dbr_profile.encode() + b"\r\n",
        ]
    if image_input:
        # Which transfer path the app uses to hand the bitmap to the SDK:
        # "uiImage" (SDK converts) or "bgrBytes" (plain BGR matrix).
        parts += [
            f"\r\n--{boundary}\r\n".encode(),
            b'Content-Disposition: form-data; name="imageInput"\r\n\r\n'
            + image_input.encode() + b"\r\n",
        ]
    parts.append(f"\r\n--{boundary}--\r\n".encode())
    body = b"".join(parts)
    req = urllib.request.Request(
        f"http://{host}:{port}/api/benchmark",
        data=body,
        headers={"Content-Type": f"multipart/form-data; boundary={boundary}",
                 "Content-Length": str(len(body))},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        # The app hand-builds JSON with String(format:) and does not escape
        # control bytes inside decoded PDF417 payloads (AAMVA tabs, binary
        # health-card data). strict=False keeps those records usable.
        return json.loads(resp.read().decode("utf-8"), strict=False)


def check_status(host: str, port: int) -> dict:
    with urllib.request.urlopen(f"http://{host}:{port}/api/status", timeout=15) as resp:
        return json.loads(resp.read().decode("utf-8"))


def load_ground_truth(dataset: Path) -> tuple[dict[str, list[str]], int]:
    gt: dict[str, list[str]] = {}
    for txt in sorted((dataset / "ground_truth").rglob("*.txt")):
        try:
            items = json.loads(txt.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            continue
        texts = [normalize(str(it.get("text", ""))) for it in items
                 if str(it.get("attrib", {}).get("Type", "")).upper() == "PDF417"]
        gt[txt.stem] = [t for t in texts if t]
    return gt, sum(len(v) for v in gt.values())


def score(dataset: Path, results: Path) -> dict:
    gt, total_codes = load_ground_truth(dataset)
    if not gt:
        raise SystemExit(f"No ground truth .txt files under {dataset / 'ground_truth'}")

    per_image_dir = results / "per_image"
    rows = []
    correct = Counter()
    returned = Counter()
    times: dict[str, list[float]] = {e: [] for e in ENGINES}
    errors = Counter()

    for stem in sorted(gt):
        f = per_image_dir / f"{stem}.json"
        if not f.exists():
            continue
        data = json.loads(f.read_text(encoding="utf-8"), strict=False)
        row = {"image": stem, "ground_truth": len(gt[stem])}
        for engine in ENGINES:
            run = data.get(engine) or {}
            if run.get("error"):
                errors[engine] += 1
            preds = [normalize(str(b.get("text", ""))) for b in run.get("barcodes", [])
                     if is_pdf417(str(b.get("format", "")))]
            # One-to-one match against the ground-truth payloads on this image.
            remaining = Counter(gt[stem])
            hits = 0
            for p in preds:
                if remaining.get(p, 0) > 0:
                    remaining[p] -= 1
                    hits += 1
            correct[engine] += hits
            returned[engine] += len(preds)
            t = float(run.get("timeMs") or 0)
            times[engine].append(t)
            row[engine] = {"correct": hits, "returned_pdf417": len(preds),
                           "timeMs": t, "error": run.get("error")}
        rows.append(row)

    n_images = len(rows)
    summary = {
        "device": "iPhone 13 (see results/device.json)",
        "images_scored": n_images,
        "images_in_manifest": len(json.loads((dataset / "project_manifest.json").read_text())["info"]["images"]),
        "total_ground_truth_codes": total_codes,
        "scoring": "reading rate = returned PDF417 results / ground-truth codes (same "
                   "count-the-results rule as the original benchmark); "
                   "payload_verified = exact normalized text match",
        "engines": {},
    }
    for engine in ENGINES:
        # The original benchmark counts every returned result. Strict payload
        # matching is kept as a second metric because several ground-truth
        # entries are UTF-16BE hex dumps of binary payloads while the SDKs
        # return the raw decoded bytes as text, so text equality is not a
        # reliable success signal for those images.
        rate = 100.0 * returned[engine] / total_codes if total_codes else 0.0
        verified = 100.0 * correct[engine] / total_codes if total_codes else 0.0
        avg = sum(times[engine]) / len(times[engine]) if times[engine] else 0.0
        summary["engines"][engine] = {
            "label": ENGINE_LABELS[engine],
            "reading_rate_pct": round(rate, 2),
            "returned_pdf417_codes": returned[engine],
            "payload_verified_codes": correct[engine],
            "payload_verified_rate_pct": round(verified, 2),
            "avg_time_ms": round(avg, 2),
            "images_with_error": errors[engine],
        }
    summary["per_image"] = rows
    return summary


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8080)
    ap.add_argument("--dataset", default="dataset")
    ap.add_argument("--output", default="results")
    ap.add_argument("--score-only", action="store_true")
    ap.add_argument("--limit", type=int, default=0, help="only run the first N images (smoke test)")
    ap.add_argument("--dbr-profile", default=None,
                    help="Dynamsoft profile selected inside the app: full, noNeural, noNeural2300, "
                         "full2300, default, neuralOnly, pdf417Tuned. Omit to leave the app's current "
                         "setting alone. Images are always uploaded untouched; the only scaling is the "
                         "SDK's own scaleDownThreshold template parameter.")
    ap.add_argument("--image-input", default=None, choices=["uiImage", "bgrBytes"],
                    help="How the app hands the bitmap to the SDK: uiImage (SDK converts "
                         "the UIImage) or bgrBytes (app packs a plain BGR matrix first).")
    args = ap.parse_args()

    here = Path(__file__).resolve().parent
    dataset = (here / args.dataset).resolve()
    results = (here / args.output).resolve()
    (results / "per_image").mkdir(parents=True, exist_ok=True)

    if not args.score_only:
        try:
            status = check_status(args.host, args.port)
        except Exception as exc:
            raise SystemExit(f"Cannot reach the app at {args.host}:{args.port}: {exc}")
        print(f"app status: {status}", flush=True)
        if status.get("dynamsoft") is False:
            print("WARNING: Dynamsoft license is NOT valid; its column will be empty.", flush=True)
        (results / "device.json").write_text(json.dumps({"app_status": status, "host": args.host,
                                                         "port": args.port, "started_at": time.strftime("%Y-%m-%d %H:%M:%S")}, indent=2))

        names = json.loads((dataset / "project_manifest.json").read_text())["info"]["images"]
        if args.limit:
            names = names[: args.limit]
        for i, name in enumerate(names, 1):
            path = dataset / "images" / name
            out = results / "per_image" / f"{Path(name).stem}.json"
            if out.exists() and out.stat().st_size > 2:
                print(f"[{i}/{len(names)}] {name} — cached", flush=True)
                continue
            if not path.exists():
                print(f"[{i}/{len(names)}] {name} — MISSING IMAGE", flush=True)
                continue
            try:
                data = post_image(args.host, args.port, path,
                                  dbr_profile=args.dbr_profile,
                                  image_input=args.image_input)
                data["fileName"] = name
                out.write_text(json.dumps(data, ensure_ascii=False, indent=2))
                counts = ", ".join(f"{e}={(data.get(e) or {}).get('count', '?')}" for e in ENGINES)
                print(f"[{i}/{len(names)}] {name} — {counts}", flush=True)
            except Exception as exc:
                print(f"[{i}/{len(names)}] {name} — FAILED: {exc}", flush=True)

    summary = score(dataset, results)
    if args.dbr_profile:
        summary["dbr_profile"] = args.dbr_profile
        pre = []
        for stem in sorted(gt for gt in [p.stem for p in (results / "per_image").glob("*.json")]):
            d = json.loads((results / "per_image" / f"{stem}.json").read_text(encoding="utf-8"), strict=False)
            p = (d.get("dynamsoft") or {}).get("preprocessMs")
            if p:
                pre.append(float(p))
        if pre:
            summary["dynamsoft_preprocess"] = {
                "images_resized": len(pre),
                "avg_preprocess_ms": round(sum(pre) / len(pre), 2),
                "note": "subset of avg_time_ms: in-app resize, included in the measured decode time",
            }
    (results / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2))

    lines = [
        f"| SDK | Detected / {summary['total_ground_truth_codes']} | Reading Rate | Payload-verified | Avg time (ms/image) |",
        "|---|---:|---:|---:|---:|",
    ]
    for e in ENGINES:
        s = summary["engines"][e]
        lines.append(f"| {s['label']} | {s['returned_pdf417_codes']} / {summary['total_ground_truth_codes']} | "
                     f"{s['reading_rate_pct']:.2f}% | {s['payload_verified_rate_pct']:.2f}% | {s['avg_time_ms']:.2f} |")
    (results / "summary.md").write_text("\n".join(lines) + "\n")
    print("\n" + "\n".join(lines))
    print(f"\nscored {summary['images_scored']} images -> {results / 'summary.json'}")


if __name__ == "__main__":
    main()
