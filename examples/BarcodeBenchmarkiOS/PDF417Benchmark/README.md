# PDF417 Benchmark on iOS

On-device re-run of the [PDF417 Barcode Scanner SDK Benchmark](https://www.dynamsoft.com/codepool/pdf417-reading-benchmark-and-comparison.html)
article, using the `BarcodeBenchmarkiOS` app in this repository. All 78 images
and 88 PDF417 codes from the public Dynamsoft benchmark dataset were decoded on
an iPhone 13.

The table below is kept in sync with the article: **Dynamsoft Barcode Reader
97.73% (tuned) / 78.41% (default)**, Apple Vision 93.18%, Google ML Kit
63.64%, ZXing-CPP 56.82%.

## Results (2026-12-02)

| SDK | Detected / 88 | Reading Rate | Avg time (ms/image) |
|---|---:|---:|---:|
| Dynamsoft Barcode Reader (tuned) | 86 | **97.73%** | 85.57 |
| Apple Vision | 82 | 93.18% | **33.88** |
| Dynamsoft Barcode Reader (default) | 69 | 78.41% | 202.74 |
| Google ML Kit | 56 | 63.64% | 71.91 |
| ZXing-CPP | 50 | 56.82% | 146.78 |

**Reading rate** is the number of returned PDF417 results divided by the 88
ground-truth codes — the same "count the results" rule as the original browser
benchmark and the article.

### Where each number comes from

The corpus was measured in two separate passes. They are **not** interchangeable:

| File | Pass | Used for |
|---|---|---|
| `results/tuned.json` | one request per image with `decoders=dbr` only; both Dynamsoft columns measured back-to-back | the two Dynamsoft rows above: **69 / 78.41% / 202.74 ms** and **86 / 97.73% / 85.57 ms** |
| `results/summary.json` | the four-reader pass on full-resolution images using the app's `full` accuracy profile | the Apple Vision / ML Kit / ZXing-CPP rows; also archives Dynamsoft's **80 / 90.91% / 227.37 ms** from that pass |
| `results/per_image/` | raw per-SDK JSON responses from the four-reader pass | re-scoring the corpus without the device |

The 90.91% figure is the earlier full-profile run, **not** the article headline.
`results/summary.json` also carries a stricter `payload_verified` metric (exact
normalized text match): Dynamsoft 64.77%, ML Kit 38.64%, Apple Vision 67.05%,
ZXing-CPP 42.05%. It is lower because several ground-truth entries are UTF-16BE
hex dumps of binary payloads (health-card / AAMVA data) while the SDKs return
the raw decoded bytes as text, so text equality is not a reliable success signal
for those images. The article does not use it as its primary metric.

## Test setup

- **Device:** iPhone 13 (`iPhone14,5`), iOS 26.5.2, Developer Mode enabled.
- **Build:** Xcode 26.6, **Release** configuration. A Debug build compiles
  zxing-cpp at `-O0` and measures roughly 13x slower (see `BenchmarkConfig.isOptimizedBuild`).
- **SDKs:** Dynamsoft Capture Vision 3.6.5000 / Barcode Reader 11.6.5000 (SPM),
  Google ML Kit Barcode Scanning 8.0.0 (CocoaPods), zxing-cpp 3.1.1 (SPM),
  Apple Vision (system framework).
- **Input:** 78 images, 116 MB, uploaded one at a time over USB to the app's
  built-in HTTP server on port 8080. The four-reader pass and the Dynamsoft
  `default` column use full-resolution originals; the Dynamsoft `tuned` column
  uploads a copy resized to 2,300 px on the longest side (OpenCV `INTER_AREA`,
  JPEG quality 95).
- **Timing:** in the four-reader pass the readers run sequentially on the same
  `UIImage` per request; `timeMs` is the decode call wall time reported by the
  app. The two Dynamsoft columns come from a separate single-reader pass, so
  their timings are directly comparable with each other but not with the other
  three SDK timings. This matches the article's Methodology.

### Symbology scope: default all formats vs opt-in PDF417

The app keeps two independent sets of readers:

| Profile | Trigger | Formats | Dynamsoft settings |
|---|---|---|---|
| Default (`allFormats`) | no trigger: camera overlay, Image / Video views with the toggle off, HTTP without `benchmarkMode` | all (BF_ALL / MLKit `.all` / Vision 12 / ZXing 15) | stock mobile defaults (speed-tuned) |
| PDF417 (`pdf417`) | explicit opt-in only: multipart field `benchmarkMode=pdf417`, in-app "PDF417-only" toggle, or the embedded web UI checkbox | PDF417 only | full resolution + full localization list |

**The app's default behaviour is all-formats and must not be changed.** The
default is an immutable constant (`BenchmarkConfig.defaultReaderFormatMode`);
an HTTP request that omits `benchmarkMode` always resolves to it, independent
of any in-app toggle, so remote runs stay reproducible. The `dbrProfile` A/B
field is likewise honoured only in PDF417 mode — it cannot narrow the format
list of an ordinary request. The live camera views are deliberately untouched.

### Dynamsoft configurations behind the two article columns

| Column | Input | SDK settings |
|---|---|---|
| `default` | original full-resolution image | stock `ReadBarcodes_Default`: `scaleDownThreshold = 2300`, `localizationModes [2, 16, 4, 8]` — sent as `dbrProfile=default` |
| `tuned` | resized to 2,300 px on the longest side **before upload** | full eight-mode localization `[2, 8, 4, 16, 512, 32, 128, -1]` (including the neural-network localizer) and `scaleDownThreshold = 99999` — sent as `dbrProfile=full` |

The tuned figure is **input-side preprocessing plus a runtime profile**, not a
single template flag. Resizing the image before handing it to the SDK is **not**
equivalent to setting `scaleDownThreshold = 2300` inside the SDK: on this device
the internal setting does not reproduce the tuned result. Keeping the
neural-network localizer in the eight-mode list matters as well — removing it
costs roughly ten codes.

Mobile defaults are tuned for a continuous camera stream: they downscale images
above 2,300 px and use a short localization list, which loses small-module
PDF417 codes in this corpus. `BenchmarkConfig.dynamsoftAccuracyTuning`,
`dynamsoftScaleDownThreshold` and `dynamsoftFullLocalization` define the app's
`full` profile used by the opt-in PDF417 reader set and by `run_benchmark.py`;
it mirrors the `accuracy` tuning of the desktop Python runner
(`examples/official/benchmark-legacy/common/benchmark_dynamsoft.py` in
`yushulx/python-barcode-qrcode-sdk`).

### Archived earlier passes

| Pass | Dynamsoft reading rate | Avg time |
|---|---:|---:|
| `run_all_formats/` — all formats, mobile defaults | 77.27% | 180.60 ms |
| `run_pdf417_default/` — PDF417 only, mobile defaults | 78.41% | 168.56 ms |
| `results/` — PDF417 only + `full` profile, original images | 90.91% | 227.37 ms |

These are historical passes kept for comparison and were all rescored with the
same "returned results" rule. Restricting the format list alone barely moves the
reading rate but cuts ZXing-CPP's time from 360.63 ms to 146.56 ms. The
article's headline Dynamsoft numbers are the two columns in `results/tuned.json`,
not the 90.91% archived row.

## Reproduce

1. **Get the dataset** (78 images + ground truth; SHA-256 values match the ones
   published in the article). The image corpus is **not** stored in Git:
   `dataset/images/` (116 MB) and `dataset/results.zip` are excluded by both
   the repository-root `.gitignore` and `PDF417Benchmark/.gitignore`. This
   command is the only supported way to obtain them:

   ```bash
   python3 download_dataset.py --project PDF417 --output dataset
   # behind a proxy: add --proxy http://127.0.0.1:7897
   # dataset/project_manifest.json  b44a499a6462116835c5f7f353f2e8bdcae6251174d01f819b1b2762ac28f5a6
   # dataset/results.zip           eef54a28a4798db090962ea4e6c1bcf669e575dd1ea04919e4b280f10ad34a90
   ```

   Only `dataset/project_manifest.json`, `dataset/ground_truth/` and the
   scored `results/` JSON files are committed, so a fresh clone can re-score
   the whole corpus after running the downloader.

2. **Build and run.** Add a valid Dynamsoft license to
   `BenchmarkConfig.dynamsoftLicenseKey` (a 30-day trial works), open
   `BarcodeBenchmark.xcworkspace`, select the physical iPhone, and run a
   **Release** build. The embedded HTTP server starts automatically on launch
   (`BenchmarkConfig.autoStartServer`).

3. **Forward the port over USB** (libimobiledevice):

   ```bash
   idevice_id -l                       # get the UDID
   iproxy -u <UDID> 8080:8080
   curl --noproxy '*' http://127.0.0.1:8080/api/status
   # {"status":"running","dynamsoft":true,"dynamsoftLicense":"valid", ...}
   ```

4. **Run the corpus and score it:**

   ```bash
   python3 run_benchmark.py --host 127.0.0.1 --port 8080
   python3 make_charts.py --images-dir <codepool>/img/2021/pdf417_benchmark
   ```

   `run_benchmark.py` sends `benchmarkMode=pdf417` on every upload and
   reproduces the `results/summary.json` pass (the app's `full` profile on
   original images). The two Dynamsoft columns in `results/tuned.json` were
   produced against the same endpoint with two extra multipart fields:
   `decoders=dbr` plus `dbrProfile=default` on the original image, and
   `decoders=dbr` plus `dbrProfile=full` on a copy resized to 2,300 px.
   `make_charts.py` regenerates the SVG charts from `results/summary.json`;
   the article's two Dynamsoft bars are taken from `results/tuned.json`.

   `run_benchmark.py` caches each image's raw JSON in `results/per_image/`, so
   an interrupted pass resumes where it left off. `--score-only` recomputes the
   aggregates without touching the device. The app hand-builds its JSON and
   does not escape control bytes in binary payloads, so the runner parses with
   `strict=False`.

## Directory layout

```
PDF417Benchmark/
├── README.md                 this file
├── download_dataset.py       fetches images + ground truth from Dynamsoft
├── run_benchmark.py          uploads each image, caches JSON, scores the run
├── make_charts.py            regenerates the two article SVG charts
├── dataset/
│   ├── project_manifest.json 78 image names
│   ├── ground_truth/         78 .txt files (payload + 4 corners)
│   ├── results.zip           gitignored, fetched on demand
│   └── images/               78 JPEGs (116 MB), gitignored, fetched on demand
└── results/
    ├── per_image/            78 raw per-SDK JSON responses (four-reader pass)
    ├── device.json           app status / license at run time
    ├── summary.json          four-reader aggregates + per-image table
    ├── summary.md            Markdown table for that pass
    ├── tuned.json            the two Dynamsoft article columns (default / tuned)
    ├── run_all_formats/      archived first pass
    └── run_pdf417_default/   archived second pass
```
