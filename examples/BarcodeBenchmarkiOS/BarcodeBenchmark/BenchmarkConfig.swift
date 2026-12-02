//
//  BenchmarkConfig.swift
//  BarcodeBenchmark
//
//  Global configuration for benchmark settings
//

import Foundation
import ZXingCpp

class BenchmarkConfig {
    
    /// Toggle to show/hide benchmark time in UI
    static var showBenchmarkTime: Bool = false
    
    /// Toggle to use custom Dynamsoft template or default built-in template
    static var useCustomTemplate: Bool = false

    /// Symbology scope for a benchmark run. The app's stock behaviour — and
    /// therefore the DEFAULT — is `.allFormats`: Dynamsoft BF_ALL, MLKit `.all`,
    /// all Vision symbologies and the full ZXing format list. Nothing in the
    /// default path is allowed to narrow that list.
    ///
    /// `.pdf417` is an OPT-IN trigger for the codepool PDF417 corpus only:
    ///   • HTTP: multipart field `benchmarkMode=pdf417` on POST /api/benchmark
    ///   • app UI: the "PDF417-only" toggle on the Image / Video screens
    ///   • embedded web UI: the "PDF417-only" checkbox
    /// Omitting the trigger everywhere keeps the original all-format behaviour.
    enum ReaderFormatMode: String, CaseIterable {
        case allFormats = "allFormats"
        case pdf417 = "pdf417"
    }

    /// Immutable default. HTTP requests that omit `benchmarkMode` always resolve
    /// to this, regardless of any in-app toggle, so remote runs stay reproducible.
    /// There is deliberately NO mutable global mode: the only triggers are the
    /// per-request multipart field and the per-screen toggles, both off by default.
    static let defaultReaderFormatMode: ReaderFormatMode = .allFormats

    /// DSBarcodeFormatPDF417 (1 << 25) from DSBarcodeFormat.h.
    static let dynamsoftPDF417: UInt = 1 << 25

    /// Mirror the "accuracy" tuning of the published Python runner
    /// (examples/official/benchmark-legacy/common/benchmark_dynamsoft.py):
    /// keep full resolution (the default 2300px threshold shrinks 2688px+
    /// originals and loses small-module PDF417 codes) and use the full
    /// localization mode list.
    static let dynamsoftAccuracyTuning: Bool = true
    static let dynamsoftScaleDownThreshold: Int = 99999
    /// ConnectedBlocks, Lines, Statistics, ScanDirectly, NeuralNetwork,
    /// StatisticsMarks, Centre, End (see DSBarcodeReaderModes.h).
    static let dynamsoftFullLocalization: [Int] = [2, 8, 4, 16, 512, 32, 128, -1]

    /// How the received bitmap is handed to the barcode SDK.
    ///
    /// `uiImage` passes `UIImage` straight to `captureFromImage`, which lets the
    /// SDK do its own UIImage -> pixel-buffer conversion. `pixelBuffer` converts
    /// once to a plain BGRA `CVPixelBuffer` first, matching what a desktop runner
    /// gives the SDK: an explicit, colour-space-free pixel matrix. The SDK
    /// settings are identical either way, so this isolates the transfer path.
    enum ImageInputMode: String, CaseIterable {
        case uiImage  = "uiImage"
        case bgrBytes = "bgrBytes"
    }

    /// The complete `ReadBarcodes_Default` chain exported verbatim from the
    /// desktop Python package (`Templates/DBR-PresetTemplates.json` in
    /// dynamsoft_capture_vision_bundle 3.6.5000), trimmed to the templates the
    /// default preset references. Nothing inside is modified.
    ///
    /// It differs from the iOS mobile preset in ways that matter:
    ///   * an ST_REGION_PREDETECTION section (SST_PREDETECT_REGIONS)
    ///   * SST_LOCALIZE_BARCODES in addition to candidate localization
    ///   * SST_RESIST_DEFORMATION / SST_COMPLEMENT_BARCODE / SST_SCALE_BARCODE_IMAGE
    ///     before decoding
    ///   * SST_DETECT_TEXT_ZONES + SST_REMOVE_TEXT_ZONES_FROM_BINARY image stages
    ///   * MirrorMode MM_BOTH on the 2D format set
    static let pythonDefaultTemplateJSON: String = """
    {
      "CaptureVisionTemplates": [
        {
          "Name": "ReadBarcodes_Default",
          "ImageROIProcessingNameArray": ["roi-read-barcodes"]
        }
      ],
      "TargetROIDefOptions": [
        {
          "Name": "roi-read-barcodes",
          "TaskSettingNameArray": ["task-read-barcodes"]
        }
      ],
      "BarcodeReaderTaskSettingOptions": [
        {
          "Name": "task-read-barcodes",
          "ExpectedBarcodesCount": 0,
          "BarcodeFormatIds": ["BF_DEFAULT"],
          "BarcodeFormatSpecificationNameArray": ["bfs1", "bfs2"],
          "SectionArray": [
            {
              "Section": "ST_REGION_PREDETECTION",
              "ImageParameterName": "ip-read-barcodes",
              "StageArray": [
                { "Stage": "SST_PREDETECT_REGIONS" }
              ]
            },
            {
              "Section": "ST_BARCODE_LOCALIZATION",
              "ImageParameterName": "ip-read-barcodes",
              "StageArray": [
                { "Stage": "SST_LOCALIZE_CANDIDATE_BARCODES" },
                { "Stage": "SST_LOCALIZE_BARCODES" }
              ]
            },
            {
              "Section": "ST_BARCODE_DECODING",
              "ImageParameterName": "ip-read-barcodes",
              "StageArray": [
                { "Stage": "SST_RESIST_DEFORMATION" },
                { "Stage": "SST_COMPLEMENT_BARCODE" },
                { "Stage": "SST_SCALE_BARCODE_IMAGE" },
                { "Stage": "SST_DECODE_BARCODES" }
              ]
            }
          ]
        }
      ],
      "BarcodeFormatSpecificationOptions": [
        {
          "Name": "bfs1",
          "BarcodeFormatIds": ["BF_PDF417", "BF_QR_CODE", "BF_DATAMATRIX", "BF_AZTEC",
                               "BF_MICRO_QR", "BF_MICRO_PDF417", "BF_DOTCODE"],
          "MirrorMode": "MM_BOTH"
        },
        {
          "Name": "bfs2",
          "BarcodeFormatIds": ["BF_ALL"],
          "MirrorMode": "MM_NORMAL"
        }
      ],
      "ImageParameterOptions": [
        {
          "Name": "ip-read-barcodes",
          "ApplicableStages": [
            {
              "Stage": "SST_DETECT_TEXT_ZONES",
              "TextDetectionMode": { "Mode": "TTDM_LINE", "Direction": "UNKNOWN", "Sensitivity": 3 }
            },
            {
              "Stage": "SST_REMOVE_TEXT_ZONES_FROM_BINARY",
              "IfEraseTextZone": 1
            }
          ]
        }
      ]
    }
    """

    /// `ReadBarcodes_ReadRateFirst` exported verbatim from the desktop Python
    /// package. This is the preset the desktop 94.32% run uses: it adds inverted
    /// grayscale transformation, `SST_SCALE_IMAGE` on the shorter edge, and
    /// `ExpectedBarcodesCount: 999` so every symbol on the page is reported.
    static let pythonReadRateTemplateJSON: String = """
    {
      "CaptureVisionTemplates": [
        {
          "Name": "ReadBarcodes_ReadRateFirst",
          "ImageROIProcessingNameArray": ["roi-read-barcodes-read-rate"],
          "Timeout": 100000
        }
      ],
      "TargetROIDefOptions": [
        {
          "Name": "roi-read-barcodes-read-rate",
          "TaskSettingNameArray": ["task-read-barcodes-read-rate"]
        }
      ],
      "BarcodeReaderTaskSettingOptions": [
        {
          "Name": "task-read-barcodes-read-rate",
          "ExpectedBarcodesCount": 999,
          "BarcodeFormatIds": ["BF_DEFAULT"],
          "BarcodeFormatSpecificationNameArray": ["bfs1-read-rate-first", "bfs2-read-rate-first"],
          "SectionArray": [
            {
              "Section": "ST_REGION_PREDETECTION",
              "ImageParameterName": "ip-read-barcodes-read-rate",
              "StageArray": [
                { "Stage": "SST_PREDETECT_REGIONS" }
              ]
            },
            {
              "Section": "ST_BARCODE_LOCALIZATION",
              "ImageParameterName": "ip-read-barcodes-read-rate",
              "StageArray": [
                {
                  "Stage": "SST_LOCALIZE_CANDIDATE_BARCODES",
                  "LocalizationModes": [
                    { "Mode": "LM_CONNECTED_BLOCKS" },
                    { "Mode": "LM_LINES" },
                    { "Mode": "LM_STATISTICS" }
                  ]
                },
                { "Stage": "SST_LOCALIZE_BARCODES" }
              ]
            },
            {
              "Section": "ST_BARCODE_DECODING",
              "ImageParameterName": "ip-read-barcodes-read-rate",
              "StageArray": [
                { "Stage": "SST_RESIST_DEFORMATION" },
                { "Stage": "SST_COMPLEMENT_BARCODE" },
                { "Stage": "SST_SCALE_BARCODE_IMAGE" },
                { "Stage": "SST_DECODE_BARCODES" }
              ]
            }
          ]
        }
      ],
      "BarcodeFormatSpecificationOptions": [
        {
          "Name": "bfs1-read-rate-first",
          "BarcodeFormatIds": ["BF_PDF417", "BF_QR_CODE", "BF_DATAMATRIX", "BF_AZTEC",
                               "BF_MICRO_QR", "BF_MICRO_PDF417", "BF_DOTCODE"],
          "MirrorMode": "MM_BOTH"
        },
        {
          "Name": "bfs2-read-rate-first",
          "BarcodeFormatIds": ["BF_ALL"],
          "MirrorMode": "MM_NORMAL"
        }
      ],
      "ImageParameterOptions": [
        {
          "Name": "ip-read-barcodes-read-rate",
          "ApplicableStages": [
            {
              "Stage": "SST_DETECT_TEXT_ZONES",
              "TextDetectionMode": { "Mode": "TTDM_LINE", "Direction": "UNKNOWN", "Sensitivity": 3 }
            },
            {
              "Stage": "SST_REMOVE_TEXT_ZONES_FROM_BINARY",
              "IfEraseTextZone": 1
            },
            {
              "Stage": "SST_TRANSFORM_GRAYSCALE",
              "GrayscaleTransformationModes": [
                { "Mode": "GTM_ORIGINAL" },
                { "Mode": "GTM_INVERTED" }
              ]
            },
            {
              "Stage": "SST_SCALE_IMAGE",
              "ImageScaleSetting": {
                "ScaleType": "ST_SCALE_DOWN",
                "ReferenceEdge": "RE_SHORTER_EDGE",
                "EdgeLengthThreshold": 100000
              }
            }
          ]
        }
      ]
    }
    """

    /// The desktop `ReadBarcodes_Default` chain with an explicit localization
    /// mode list added to its candidate-localization stage.
    ///
    /// The preset itself leaves `SST_LOCALIZE_CANDIDATE_BARCODES` without a
    /// `LocalizationModes` field, so the SDK picks its internal defaults. This
    /// variant pins the list explicitly and puts the PDF417 neural-network
    /// localizer first, keeping the desktop chain's pre-detection / deformation /
    /// barcode-scaling stages while staying far cheaper than ReadRateFirst.
    static func pythonDefaultNeuralTemplateJSON(modes: [Int]) -> String {
        let modeJSON = modes.enumerated().map { idx, m -> String in
            if m == 512 {
                return "{ \"Mode\": \"LM_NEURAL_NETWORK\", \"ModelNameArray\": [\"PDF417Localization\"] }"
            }
            let name: String
            switch m {
            case 2:   name = "LM_CONNECTED_BLOCKS"
            case 4:   name = "LM_STATISTICS"
            case 8:   name = "LM_LINES"
            case 16:  name = "LM_SCAN_DIRECTLY"
            case 32:  name = "LM_STATISTICS_MARKS"
            case 128: name = "LM_CENTRE"
            default:  name = "LM_END"
            }
            return "{ \"Mode\": \"\(name)\" }"
        }.joined(separator: ",\n                    ")
        return """
        {
          "CaptureVisionTemplates": [
            {
              "Name": "ReadBarcodes_Default",
              "ImageROIProcessingNameArray": ["roi-read-barcodes"]
            }
          ],
          "TargetROIDefOptions": [
            {
              "Name": "roi-read-barcodes",
              "TaskSettingNameArray": ["task-read-barcodes"]
            }
          ],
          "BarcodeReaderTaskSettingOptions": [
            {
              "Name": "task-read-barcodes",
              "ExpectedBarcodesCount": 0,
              "BarcodeFormatIds": ["BF_DEFAULT"],
              "BarcodeFormatSpecificationNameArray": ["bfs1", "bfs2"],
              "SectionArray": [
                {
                  "Section": "ST_REGION_PREDETECTION",
                  "ImageParameterName": "ip-read-barcodes",
                  "StageArray": [
                    { "Stage": "SST_PREDETECT_REGIONS" }
                  ]
                },
                {
                  "Section": "ST_BARCODE_LOCALIZATION",
                  "ImageParameterName": "ip-read-barcodes",
                  "StageArray": [
                    {
                      "Stage": "SST_LOCALIZE_CANDIDATE_BARCODES",
                      "LocalizationModes": [
                        \(modeJSON)
                      ]
                    },
                    { "Stage": "SST_LOCALIZE_BARCODES" }
                  ]
                },
                {
                  "Section": "ST_BARCODE_DECODING",
                  "ImageParameterName": "ip-read-barcodes",
                  "StageArray": [
                    { "Stage": "SST_RESIST_DEFORMATION" },
                    { "Stage": "SST_COMPLEMENT_BARCODE" },
                    { "Stage": "SST_SCALE_BARCODE_IMAGE" },
                    { "Stage": "SST_DECODE_BARCODES" }
                  ]
                }
              ]
            }
          ],
          "BarcodeFormatSpecificationOptions": [
            {
              "Name": "bfs1",
              "BarcodeFormatIds": ["BF_PDF417", "BF_QR_CODE", "BF_DATAMATRIX", "BF_AZTEC",
                                   "BF_MICRO_QR", "BF_MICRO_PDF417", "BF_DOTCODE"],
              "MirrorMode": "MM_BOTH"
            },
            {
              "Name": "bfs2",
              "BarcodeFormatIds": ["BF_ALL"],
              "MirrorMode": "MM_NORMAL"
            }
          ],
          "ImageParameterOptions": [
            {
              "Name": "ip-read-barcodes",
              "ApplicableStages": [
                {
                  "Stage": "SST_DETECT_TEXT_ZONES",
                  "TextDetectionMode": { "Mode": "TTDM_LINE", "Direction": "UNKNOWN", "Sensitivity": 3 }
                },
                {
                  "Stage": "SST_REMOVE_TEXT_ZONES_FROM_BINARY",
                  "IfEraseTextZone": 1
                }
              ]
            }
          ]
        }
        """
    }

    /// Longest-side cap applied by `ReadBarcodes_Default` through the template
    /// parameter `scaleDownThreshold`. Kept as a named constant so the tuned
    /// profiles and the article describe the same number.
    static let defaultScaleDownThreshold: Int = 2300

    /// PDF417-specialised template built from the SDK's own `task-pdf-417`
    /// task setting. The stock `ReadBarcodes_Default` path uses the generic
    /// `OneDLocalization` model and a single DIRECT_BINARIZATION pass, which is
    /// why tuning modes on it plateaus. This template uses the dedicated
    /// `PDF417Localization` Core ML model plus three deblur passes, and scales
    /// with the same `scaleDownThreshold` parameter - no caller-side resize.
    static func pdf417Template(scaleDownThreshold: Int) -> String {
        """
        {
            "GlobalParameter": { "IntraOpNumThreads": 2 },
            "CaptureVisionTemplates": [
                {
                    "Name": "ReadPDF417_Tuned",
                    "ImageROIProcessingNameArray": ["roi-pdf417"],
                    "MaxParallelTasks": 0,
                    "Timeout": 10000
                }
            ],
            "TargetROIDefOptions": [
                { "Name": "roi-pdf417", "TaskSettingNameArray": ["task-pdf417-tuned"] }
            ],
            "BarcodeReaderTaskSettingOptions": [
                {
                    "Name": "task-pdf417-tuned",
                    "BarcodeFormatIds": ["BF_PDF417"],
                    "ExpectedBarcodesCount": 0,
                    "MaxThreadsInOneTask": 4,
                    "SectionArray": [
                        {
                            "Section": "ST_BARCODE_LOCALIZATION",
                            "ImageParameterName": "ip-pdf417-tuned",
                            "StageArray": [{
                                "Stage": "SST_LOCALIZE_CANDIDATE_BARCODES",
                                "LocalizationModes": [
                                    { "Mode": "LM_NEURAL_NETWORK",
                                      "ModelNameArray": ["PDF417Localization"] }
                                ]
                            }]
                        },
                        {
                            "Section": "ST_BARCODE_DECODING",
                            "ImageParameterName": "ip-pdf417-tuned",
                            "StageArray": [{
                                "Stage": "SST_DECODE_BARCODES",
                                "DeblurModes": [
                                    { "Mode": "DM_BASED_ON_LOC_BIN" },
                                    { "Mode": "DM_DIRECT_BINARIZATION" },
                                    { "Mode": "DM_DEEP_ANALYSIS" },
                                    { "Mode": "DM_THRESHOLD_BINARIZATION" },
                                    { "Mode": "DM_GRAY_EQUALIZATION" }
                                ]
                            }]
                        }
                    ]
                }
            ],
            "ImageParameterOptions": [
                {
                    "Name": "ip-pdf417-tuned",
                    "ApplicableStages": [
                        {
                            "Stage": "SST_SCALE_IMAGE",
                            "ImageScaleSetting": {
                                "ScaleType": "ST_SCALE_DOWN",
                                "ReferenceEdge": "RE_LONGER_EDGE",
                                "EdgeLengthThreshold": \(scaleDownThreshold)
                            }
                        },
                        {
                            "Stage": "SST_TRANSFORM_GRAYSCALE",
                            "GrayscaleTransformationModes": [{ "Mode": "GTM_ORIGINAL" }]
                        }
                    ]
                }
            ]
        }
        """
    }

    /// Runtime-switchable Dynamsoft profiles for HTTP A/B experiments.
    /// Send `dbrProfile=<rawValue>` as a multipart field with /api/benchmark.
    /// 512 is DSLocalizationModeNeuralNetwork.
    ///
    /// Every profile decodes the image exactly as uploaded. Downscaling is the
    /// SDK's own template parameter `scaleDownThreshold`: any image whose
    /// longest side exceeds it is resized inside the SDK, so no caller has to
    /// prepare the bitmap. Stock `ReadBarcodes_Default` ships with 2300.
    enum DynamsoftProfile: String, CaseIterable {
        case full          = "full"
        case noNeural      = "noNeural"
        case noNeural2300  = "noNeural2300"
        case full2300      = "full2300"
        case defaultPreset = "default"
        case neuralOnly    = "neuralOnly"

        /// Uses the PDF417-specialised template (`PDF417Localization` model +
        /// three deblur passes) instead of mode-tweaking `ReadBarcodes_Default`.
        /// Scaling is still the SDK's `scaleDownThreshold`.
        case pdf417Tuned   = "pdf417Tuned"

        /// Loads the desktop Python `ReadBarcodes_Default` chain verbatim, so
        /// the only variable left between platforms is the SDK build itself.
        case pyTemplate    = "pyTemplate"

        /// Loads the desktop Python `ReadBarcodes_ReadRateFirst` preset verbatim.
        /// This is the preset behind the desktop 94.32% figure.
        case pyReadRate    = "pyReadRate"

        /// Desktop `ReadBarcodes_Default` with the localization mode list pinned
        /// explicitly, neural-network localizer first. Keeps the desktop chain
        /// without paying ReadRateFirst's inverted-image and full-rescan cost.
        case pyNeural      = "pyNeural"

        var usesPDF417Template: Bool { self == .pdf417Tuned }
        var usesPythonTemplate: Bool {
            self == .pyTemplate || self == .pyReadRate || self == .pyNeural
        }

        var localizationModes: [Int] {
            switch self {
            case .full, .full2300, .pdf417Tuned, .pyTemplate, .pyReadRate, .pyNeural:
                return [2, 8, 4, 16, 512, 32, 128, -1]
            case .noNeural, .noNeural2300:
                return [2, 8, 4, 16, 32, 128, -1, -1]
            case .defaultPreset:
                return [2, 16, 4, 8, -1, -1, -1, -1]
            case .neuralOnly:
                return [512, -1, -1, -1, -1, -1, -1, -1]
            }
        }

        /// SDK template parameter `scaleDownThreshold`. Images larger than this
        /// on the longest side are downscaled by the SDK itself; 99999 keeps the
        /// original resolution.
        var scaleDownThreshold: Int {
            switch self {
            case .full, .noNeural, .neuralOnly:
                return 99999
            case .full2300, .noNeural2300, .defaultPreset, .pdf417Tuned, .pyTemplate, .pyReadRate:
                return defaultScaleDownThreshold
            case .pyNeural:
                // Matches the desktop 94.32% variant: SDK downscaling disabled.
                return 99999
            }
        }
    }

    /// Web server port
    static let serverPort: UInt16 = 8080

    /// Bring the HTTP endpoint up on launch so a benchmark pass can start
    /// without tapping the toggle. Set to false to start it manually.
    static let autoStartServer: Bool = true

    /// zxing-cpp is a C++ core built by Swift Package Manager, so it inherits the
    /// app's optimization level. A Debug build compiles it at -O0, which measured
    /// ~13x slower on an iPhone 11 — numbers from that build compare nothing.
    static var isOptimizedBuild: Bool {
        #if DEBUG
        return false
        #else
        return true
        #endif
    }

    static var buildDescription: String {
        isOptimizedBuild ? "Release build" : "Debug build: ZXing-C++ timings are ~13x too slow"
    }
    
    /// Frame extraction interval for video processing (in seconds)
    static let frameInterval: Double = 0.5

    /// Upper bound on symbols per image. zxing-cpp's iOS wrapper defaults to 255,
    /// which keeps the multi-symbol scan running over every pyramid layer and the
    /// inverted bitmap even after the last symbol on the frame was found.
    static let zxingMaxSymbols: Int = 16

    /// The symbologies this corpus actually contains, matching the explicit list
    /// the C++ runner hands to zxing-cpp. Leaving the reader on "every format"
    /// adds GS1 DataBar, which has no checksum to reject a bad read, and it
    /// returns hundreds of spurious DataBar payloads on textured backgrounds.
    static let zxingFormats: [ZXIFormat] = [
        .AZTEC, .CODABAR, .CODE_39, .CODE_93, .CODE_128, .DATA_MATRIX,
        .EAN_8, .EAN_13, .ITF, .MAXICODE, .PDF_417, .QR_CODE,
        .MICRO_QR_CODE, .UPC_A, .UPC_E
    ]

    /// Dynamsoft Barcode Reader trial license. Request your own at
    /// https://www.dynamsoft.com/customer/license/trialLicense/?product=dcv&package=cross-platform
    static let dynamsoftLicenseKey: String = "DLS2eyJoYW5kc2hha2VDb2RlIjoiMjAwMDAxLTE2NDk4Mjk3OTI2MzUiLCJvcmdhbml6YXRpb25JRCI6IjIwMDAwMSIsInNlc3Npb25QYXNzd29yZCI6IndTcGR6Vm05WDJrcEQ5YUoifQ=="
    
    /// Dynamsoft Capture Vision Router template JSON
    static let dynamsoftTemplateJSON: String = """
    {
        "GlobalParameter": {
            "IntraOpNumThreads": 2
        },
        "CaptureVisionTemplates": [
            {
                "ImageROIProcessingNameArray": ["ROI_Default"],
                "Name": "ReadBarcodes_Default",
                "MaxParallelTasks": 0,
                "Timeout": 100
            }
        ],
        "TargetROIDefOptions": [
            {
                "Name": "ROI_Default",
                "TaskSettingNameArray": ["Task_Default"]
            }
        ],
        "BarcodeReaderTaskSettingOptions": [
            {
                "Name": "Task_Default",
                "BarcodeFormatIds": ["BF_DEFAULT"],
                "ExpectedBarcodesCount": 0,
                "MaxThreadsInOneTask": 1,
                "SectionArray": [
                    {
                        "ImageParameterName": "ip",
                        "Section": "ST_BARCODE_LOCALIZATION",
                        "StageArray": [
                            {
                                "Stage": "SST_LOCALIZE_CANDIDATE_BARCODES",
                                "LocalizationModes": [
                                    {
                                        "Mode": "LM_SCAN_DIRECTLY",
                                        "ModelNameArray": null
                                    }
                                ]
                            }
                        ]
                    },
                    {
                        "ImageParameterName": "ip",
                        "Section": "ST_BARCODE_DECODING",
                        "StageArray": [
                            {
                                "Stage": "SST_DECODE_BARCODES",
                                "DeblurModes": [
                                    {
                                        "Mode": "DM_DIRECT_BINARIZATION"
                                    }
                                ]
                            }
                        ]
                    }
                ]
            }
        ],
        "ImageParameterOptions": [
            {
                "ApplicableStages": [
                    {
                        "ImageScaleSetting": {
                            "EdgeLengthThreshold": 100000,
                            "ScaleType": "ST_SCALE_DOWN"
                        },
                        "Stage": "SST_SCALE_IMAGE"
                    },
                    {
                        "GrayscaleTransformationModes": [
                            {
                                "Mode": "GTM_ORIGINAL"
                            }
                        ],
                        "Stage": "SST_TRANSFORM_GRAYSCALE"
                    }
                ],
                "Name": "ip"
            }
        ]
    }
    """
}

// MARK: - Barcode Format Enum
enum BarcodeFormat: String, CaseIterable {
    case code128 = "CODE_128"
    case code39 = "CODE_39"
    case code93 = "CODE_93"
    case codabar = "CODABAR"
    case dataMatrix = "DATA_MATRIX"
    case ean13 = "EAN_13"
    case ean8 = "EAN_8"
    case itf = "ITF"
    case qrCode = "QR_CODE"
    case upcA = "UPC_A"
    case upcE = "UPC_E"
    case pdf417 = "PDF417"
    case aztec = "AZTEC"
    case unknown = "UNKNOWN"
}
