# PDF417 Benchmark on iOS

On-device re-run of the [PDF417 Barcode Scanner SDK Benchmark](https://www.dynamsoft.com/codepool/pdf417-reading-benchmark-and-comparison.html)
article with the `BarcodeBenchmarkiOS` app: 78 images / 88 PDF417 codes.

## Results

iPhone 13, iOS 26.5.2, Release build:

| SDK | Detected / 88 | Reading Rate | Avg time (ms/image) |
|---|---:|---:|---:|
| Dynamsoft Barcode Reader (desktop preset) | 77 | **87.50%** | 194.4 |
| Apple Vision | 82 | 93.18% | **33.6** |
| Dynamsoft Barcode Reader (default) | 69 | 78.41% | 208.7 |
| Google ML Kit | 56 | 63.64% | 74.0 |
| ZXing-CPP | 50 | 56.82% | 144.9 |

Desktop Python, same SDK and template, for reference:

| Configuration | Detected / 88 | Reading Rate | Avg time (ms/image) |
|---|---:|---:|---:|
| Dynamsoft (tuned) | 83 | **94.32%** | 79.8 |
| Dynamsoft (default) | 78 | 88.64% | 74.2 |

Reading rate = returned PDF417 results / 88 ground-truth codes. Raw records are
in `results/`, the cross-platform matrix in `results/platform_matrix.json`.

## Setup

- iPhone 13, iOS 26.5.2, **Release** build (Debug compiles zxing-cpp at `-O0`, ~13x slower).
- Dynamsoft Capture Vision 3.6.5000 / DBR 11.6.5000, ML Kit 8.0.0, zxing-cpp 3.1.1, Apple Vision.
- Uploaded over USB to the app's HTTP server on port 8080.

**Images are decoded exactly as stored in the dataset.** No image is resized,
re-encoded or otherwise prepared outside the SDK. The only scaling is the SDK's
own `scaleDownThreshold` template parameter.

### Dynamsoft configurations

| Profile | Settings |
|---|---|
| `default` | stock `ReadBarcodes_Default`: `scaleDownThreshold=2300`, `localizationModes [2,16,4,8]` |
| `full` | `localizationModes [2,8,4,16,512,32,128,-1]`, `scaleDownThreshold=99999` |
| `full2300` | full localization, `scaleDownThreshold=2300` |
| `pdf417Tuned` | dedicated `task-pdf-417` template: `PDF417Localization` Core ML model + 3 deblur passes |
| `pyTemplate` | desktop `ReadBarcodes_Default` from `templates/DBR-PresetTemplates.json`, loaded verbatim |

`512` is the neural-network localizer; `99999` keeps full resolution. Pass the
profile with `--dbr-profile`; the app switches it at runtime.

Measured effect of each setting (iOS): stock 69 → `full2300` 77 → `full` 77 → `pyTemplate` 77 codes.
`pyTemplate` loads the desktop preset verbatim and reaches the same 77 codes as hand-tuning.
On desktop the same direction holds: stock 78 → `scaleDownThreshold=99999` only 82
→ both 83 codes. Pre-resizing the image yourself makes both platforms worse.

### Symbology mode

The app scans **all formats by default**. PDF417-only is opt-in:

| Trigger | Readers used |
|---|---|
| HTTP field `benchmarkMode=pdf417` | PDF417-only |
| "PDF417-only" toggle in Image / Video views or web UI | PDF417-only |
| neither | stock all-format (BF_ALL / `.all` / Vision 12 / ZXing 15) |

`dbrProfile` and `imageInput` apply only in PDF417 mode; camera views are unaffected.

### Image transfer path

`imageInput` selects how the bitmap reaches the SDK, for A/B diagnosis only:

| Value | Path |
|---|---|
| `uiImage` (default) | `captureFromImage(UIImage)` — SDK does its own conversion |
| `bgrBytes` | app packs a BGRA→BGR matrix and calls `captureFromBuffer(ImageData)` |

Both paths score 69/88 on the stock template, so the iOS-desktop gap is not a
transfer-path problem.

## Reproduce

```bash
python3 download_dataset.py --project PDF417 --output dataset   # add --proxy http://127.0.0.1:7897 if needed
# Build BarcodeBenchmark.xcworkspace in Release on a physical iPhone.
iproxy -u <UDID> 8080:8080
python3 run_benchmark.py --dbr-profile default    --output results_default
python3 run_benchmark.py --dbr-profile full       --output results_full
python3 run_benchmark.py --dbr-profile pyTemplate --output results_pytemplate
# Restart the app between configurations: switching templates needs a fresh stock preset.
python3 make_charts.py --images-dir <codepool>/img/2021/pdf417_benchmark
```

`dataset/images/` (116 MB) and `dataset/results.zip` are gitignored and fetched
by the downloader; ground truth, manifest and `results/` are committed.
`run_benchmark.py` sends `benchmarkMode=pdf417`, caches raw JSON in
`results/per_image/`, and supports `--score-only` / `--limit` / `--image-input`.
