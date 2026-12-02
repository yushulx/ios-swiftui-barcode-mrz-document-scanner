# PDF417 Benchmark on iOS

On-device re-run of the [PDF417 Barcode Scanner SDK Benchmark](https://www.dynamsoft.com/codepool/pdf417-reading-benchmark-and-comparison.html)
article with the `BarcodeBenchmarkiOS` app: 78 images / 88 PDF417 codes on an
iPhone 13.

## Results

| SDK | Detected / 88 | Reading Rate | Avg time (ms/image) |
|---|---:|---:|---:|
| Dynamsoft Barcode Reader (tuned) | 86 | **97.73%** | 85.57 |
| Apple Vision | 82 | 93.18% | **33.88** |
| Dynamsoft Barcode Reader (default) | 69 | 78.41% | 202.74 |
| Google ML Kit | 56 | 63.64% | 71.91 |
| ZXing-CPP | 50 | 56.82% | 146.78 |

Reading rate = returned PDF417 results / 88 ground-truth codes. The two
Dynamsoft columns come from `results/tuned.json`, the other three from
`results/summary.json`.

## Setup

- iPhone 13, iOS 26.5.2, **Release** build (Debug compiles zxing-cpp at `-O0`, ~13x slower).
- Dynamsoft Capture Vision 3.6.5000 / DBR 11.6.5000, ML Kit 8.0.0, zxing-cpp 3.1.1, Apple Vision.
- Uploaded over USB to the app's HTTP server on port 8080. The tuned column uses a copy resized to 2,300 px on the longest side (`INTER_AREA`, JPEG q95).

### Dynamsoft configurations

| Column | Input | Settings |
|---|---|---|
| `default` | original | stock `ReadBarcodes_Default`: `scaleDownThreshold=2300`, `localizationModes [2,16,4,8]` (`dbrProfile=default`) |
| `tuned` | 2,300 px longest side | `[2,8,4,16,512,32,128,-1]`, `scaleDownThreshold=99999` (`dbrProfile=full`) |

Resizing before upload is not equivalent to setting `scaleDownThreshold=2300`
inside the SDK. Both columns were measured in one `decoders=dbr` pass.

### Symbology mode

The app scans **all formats by default**. PDF417-only is opt-in:

| Trigger | Readers used |
|---|---|
| HTTP field `benchmarkMode=pdf417` | PDF417-only |
| "PDF417-only" toggle in Image / Video views or web UI | PDF417-only |
| neither | stock all-format (BF_ALL / `.all` / Vision 12 / ZXing 15) |

`dbrProfile` applies only in PDF417 mode; camera views are unaffected.

## Reproduce

```bash
python3 download_dataset.py --project PDF417 --output dataset   # add --proxy http://127.0.0.1:7897 if needed
# Build BarcodeBenchmark.xcworkspace in Release on a physical iPhone.
iproxy -u <UDID> 8080:8080
python3 run_benchmark.py --host 127.0.0.1 --port 8080
python3 make_charts.py --images-dir <codepool>/img/2021/pdf417_benchmark
```

`dataset/images/` (116 MB) and `dataset/results.zip` are gitignored and fetched
by the downloader; ground truth, manifest and `results/` are committed.
`run_benchmark.py` sends `benchmarkMode=pdf417`, caches raw JSON in
`results/per_image/`, and supports `--score-only` / `--limit`.
