# PDF417 Benchmark on iOS

On-device re-run of the [PDF417 Barcode Scanner SDK Benchmark](https://www.dynamsoft.com/codepool/pdf417-reading-benchmark-and-comparison.html)
article with the `BarcodeBenchmarkiOS` app: 78 images / 88 PDF417 codes.

## Results

iPhone 13, iOS 26.5.2, Release build:

| SDK | Detected / 88 | Reading Rate | Avg time (ms/image) |
|---|---:|---:|---:|
| Dynamsoft Barcode Reader (desktop template + localization) | 83 | **94.32%** | 196.9 |
| Apple Vision | 82 | 93.18% | **33.3** |
| Dynamsoft Barcode Reader (iOS camera template) | 69 | 78.41% | 203.6 |
| Google ML Kit | 56 | 63.64% | 64.1 |
| ZXing-CPP | 50 | 56.82% | 143.8 |

Desktop Python, same template and settings, for reference:

| Configuration | Detected / 88 | Reading Rate | Avg time (ms/image) |
|---|---:|---:|---:|
| Desktop template + localization + `thr=99999` | 83 | **94.32%** | 86.0 |
| Desktop template as shipped | 78 | 88.64% | 76.6 |
| `ReadRateFirst` preset | 83 | 94.32% | 384.7 |

Reading rate = returned PDF417 results / 88 ground-truth codes. Raw records are
in `results/`, the cross-platform matrix in `results/platform_matrix.json`.

## Setup

- iPhone 13, iOS 26.5.2, **Release** build (Debug compiles zxing-cpp at `-O0`, ~13x slower).
- Dynamsoft Capture Vision 3.6.5000 / DBR 11.6.5000, ML Kit 8.0.0, zxing-cpp 3.1.1, Apple Vision.
- Uploaded over USB to the app's HTTP server on port 8080.

**Images are decoded exactly as stored in the dataset.** No image is resized,
re-encoded or otherwise prepared outside the SDK; the only scaling is the SDK's
own `scaleDownThreshold` template parameter.

### The iOS default template is camera-tuned

The iOS SDK's shipped `ReadBarcodes_Default` is built for a live camera preview,
so it omits stages the desktop template relies on:

| Stage group | Desktop template | iOS shipped template |
|---|---|---|
| Region pre-detection | `SST_PREDETECT_REGIONS` | — |
| Localization refinement | `SST_LOCALIZE_BARCODES` | — |
| Before decoding | deformation resistance, barcode completion, barcode image scaling | — |
| Image preparation | text-zone detection + removal from binary | — |
| Mirror mode | `MM_BOTH` on 2D formats | normal only |

Load the desktop template from `templates/` when decoding still images.

### Dynamsoft profiles

| Profile | Template / settings |
|---|---|
| `default` | iOS camera-tuned `ReadBarcodes_Default`, unchanged |
| `pyTemplate` | desktop `ReadBarcodes_Default` (`templates/DBR-Default.json`), verbatim |
| `pyNeural` | desktop template + explicit localization list + `scaleDownThreshold=99999` — **best result** |
| `pyReadRate` | desktop `ReadBarcodes_ReadRateFirst` (`templates/DBR-ReadRateFirst.json`), verbatim |
| `full` | iOS template + 8-mode localization + `thr=99999` |
| `full2300` | iOS template + 8-mode localization + `thr=2300` |

Progression on device: `default` 69 → `pyTemplate` 77 → `full` 80 → `pyNeural` 83 codes.
`pyReadRate` also reaches 83 but costs 639.5 ms against 196.9 ms, so the
localization list is the better trade.

### Symbology mode

The app scans **all formats by default**. PDF417-only is opt-in:

| Trigger | Readers used |
|---|---|
| HTTP field `benchmarkMode=pdf417` | PDF417-only |
| "PDF417-only" toggle in Image / Video views or web UI | PDF417-only |
| neither | stock all-format (BF_ALL / `.all` / Vision 12 / ZXing 15) |

`dbrProfile` and `imageInput` apply only in PDF417 mode; camera views are unaffected.

### Template switching

Applying a template with `initSettings` replaces whatever was loaded, while
`updateSettings` only patches the current one. Reverting from a custom template
therefore rebuilds the `CaptureVisionRouter`; without that reset a "default" run
keeps executing the previous chain and reports inflated numbers.
`initSettingsFromFile` is not a usable reset because the preset lives inside the
framework bundle, not the app bundle.

### Image transfer path

`imageInput` selects how the bitmap reaches the SDK, for A/B diagnosis only:

| Value | Path |
|---|---|
| `uiImage` (default) | `captureFromImage(UIImage)` — SDK does its own conversion |
| `bgrBytes` | app packs a BGRA→BGR matrix and calls `captureFromBuffer(ImageData)` |

Both paths score the same, so the platform gap is not a transfer-path problem.

## Reproduce

```bash
python3 download_dataset.py --project PDF417 --output dataset   # add --proxy http://127.0.0.1:7897 if needed
# Build BarcodeBenchmark.xcworkspace in Release on a physical iPhone.
iproxy -u <UDID> 8080:8080
python3 run_benchmark.py --dbr-profile default    --output results_default
python3 run_benchmark.py --dbr-profile pyTemplate --output results_template
python3 run_benchmark.py --dbr-profile pyNeural   --output results_tuned
python3 make_charts.py --images-dir <codepool>/img/2021/pdf417_benchmark
```

`dataset/images/` (116 MB) and `dataset/results.zip` are gitignored and fetched
by the downloader; ground truth, manifest and `results/` are committed.
`run_benchmark.py` sends `benchmarkMode=pdf417`, caches raw JSON in
`results/per_image/`, and supports `--score-only` / `--limit` / `--image-input`.
