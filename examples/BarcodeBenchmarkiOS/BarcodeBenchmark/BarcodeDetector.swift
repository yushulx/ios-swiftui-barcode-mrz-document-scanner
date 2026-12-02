//
//  BarcodeDetector.swift
//  BarcodeBenchmark
//
//  Barcode detector implementations for Dynamsoft, MLKit, and Apple Vision
//

import UIKit
import AVFoundation
import Vision
import CoreImage

// MARK: - Dynamsoft Barcode Detector

/// One CIContext for the whole app. Creating one per frame costs more than the
/// pixel buffer conversion it performs.
extension CIContext {
    static let shared = CIContext(options: [.cacheIntermediates: false])
}

#if canImport(DynamsoftCaptureVisionBundle)
import DynamsoftCaptureVisionBundle
import DynamsoftBarcodeReaderBundle

class DynamsoftBarcodeDetector: NSObject, BarcodeDetector, LicenseVerificationListener {

    private var cvr: CaptureVisionRouter
    private let pdf417Profile: Bool
    /// nil = license check still in flight, false = rejected or expired.
    private(set) var licenseVerified: Bool?
    /// Last profile applied through the HTTP A/B hook, plus what the SDK read back.
    private(set) var activeProfile: BenchmarkConfig.DynamsoftProfile = .full
    private(set) var activeSettingsDescription: String = "initial"
    /// Which transfer path is used; switchable over HTTP for A/B runs.
    var inputMode: BenchmarkConfig.ImageInputMode = .uiImage

    /// - Parameter pdf417Profile: true ONLY for the opt-in PDF417 reader set.
    ///   The default (`false`) keeps the stock all-format, speed-tuned camera
    ///   configuration and is used by every non-triggered benchmark path.
    init(pdf417Profile: Bool = false) {
        self.pdf417Profile = pdf417Profile
        cvr = CaptureVisionRouter()
        super.init()
        LicenseManager.initLicense(BenchmarkConfig.dynamsoftLicenseKey, verificationDelegate: self)
        do {
            let settings = try cvr.getSimplifiedSettings("ReadBarcodes_Default")
            if pdf417Profile {
                settings.barcodeSettings?.barcodeFormatIds =
                    DynamsoftCaptureVisionBundle.BarcodeFormat(rawValue: BenchmarkConfig.dynamsoftPDF417)
                // Mobile defaults are tuned for a camera stream: they downscale
                // images above 2300 px and use a short localization list. The
                // published desktop benchmark keeps full resolution and the
                // full localization list, which is required for small-module
                // PDF417 codes in this corpus.
                if BenchmarkConfig.dynamsoftAccuracyTuning {
                    settings.barcodeSettings?.scaleDownThreshold = BenchmarkConfig.dynamsoftScaleDownThreshold
                    settings.barcodeSettings?.localizationModes =
                        BenchmarkConfig.dynamsoftFullLocalization.map { NSNumber(value: $0) }
                }
            } else {
                // BF_ALL — unchanged stock behaviour for the camera overlay and
                // every benchmark that did not opt into the PDF417 trigger.
                settings.barcodeSettings?.barcodeFormatIds = DynamsoftCaptureVisionBundle.BarcodeFormat(rawValue: 0xFFFF_FFFE_FFFF_FFFF)
            }
            try cvr.updateSettings("ReadBarcodes_Default", settings: settings)
        } catch {
            print("Dynamsoft settings error: \(error.localizedDescription)")
        }
    }

    func onLicenseVerified(_ isSuccess: Bool, error: Error?) {
        licenseVerified = isSuccess
        if !isSuccess {
            print("Dynamsoft license error: \(error?.localizedDescription ?? "Unknown error")")
        }
    }

    /// Switch the opt-in PDF417 reader at runtime for HTTP A/B experiments.
    /// Refuses to touch the default all-format reader, so a stray `dbrProfile`
    /// field can never narrow the symbology list of an ordinary request.
    /// The settings are read back afterwards so /api/status can prove the SDK
    /// actually accepted the localization list and downscale threshold.
    @discardableResult
    func applyProfile(_ profile: BenchmarkConfig.DynamsoftProfile) -> Bool {
        guard pdf417Profile else {
            activeSettingsDescription = "ignored: default reader stays BF_ALL"
            return false
        }
        do {
            if profile.usesPythonTemplate {
                // Load a desktop preset verbatim. No settings are layered on top,
                // so the only remaining variable versus Python is the SDK build.
                let json: String
                var desc: String
                switch profile {
                case .pyReadRate:
                    json = BenchmarkConfig.pythonReadRateTemplateJSON
                    desc = "template=python ReadBarcodes_ReadRateFirst (verbatim)"
                case .pyNeural:
                    // Desktop chain + pinned localization list. `scaleDownThreshold`
                    // is applied afterwards via the simplified settings so the
                    // desktop `thr=99999` variant can be reproduced exactly.
                    json = BenchmarkConfig.pythonDefaultNeuralTemplateJSON(
                        modes: profile.localizationModes)
                    desc = "template=python ReadBarcodes_Default + neural localization"
                default:
                    json = BenchmarkConfig.pythonDefaultTemplateJSON
                    desc = "template=python ReadBarcodes_Default (verbatim)"
                }
                _ = try cvr.initSettings(json)
                if profile == .pyNeural {
                    // Match the desktop variant that turns SDK downscaling off.
                    let s = try cvr.getSimplifiedSettings("ReadBarcodes_Default")
                    s.barcodeSettings?.scaleDownThreshold = profile.scaleDownThreshold
                    _ = try cvr.updateSettings("ReadBarcodes_Default", settings: s)
                    desc += " thr=\(profile.scaleDownThreshold)"
                }
                activeSettingsDescription = desc
                activeProfile = profile
                return true
            }
            if profile.usesPDF417Template {
                // Load the PDF417-specialised template. Its own SST_SCALE_IMAGE
                // stage does the downscaling at `scaleDownThreshold`, so the
                // uploaded bitmap is still never touched by the caller.
                let json = BenchmarkConfig.pdf417Template(
                    scaleDownThreshold: profile.scaleDownThreshold)
                _ = try cvr.initSettings(json)
                activeSettingsDescription = "template=ReadPDF417_Tuned thr=\(profile.scaleDownThreshold)"
                activeProfile = profile
                return true
            }
            // Leaving any custom template MUST restore the stock preset. A fresh
            // CaptureVisionRouter is the only reliable reset: `initSettingsFromFile`
            // cannot find "dcv-mobile-templates.json" at runtime because the file
            // lives inside the framework bundle, not the app bundle, so that call
            // failed silently and left the previous chain running. Rebuilding the
            // router drops every setting back to the SDK's shipped defaults.
            if activeProfile.usesPDF417Template || activeProfile.usesPythonTemplate {
                let fresh = CaptureVisionRouter()
                LicenseManager.initLicense(BenchmarkConfig.dynamsoftLicenseKey,
                                           verificationDelegate: self)
                cvr = fresh
                activeSettingsDescription = "reset via fresh CaptureVisionRouter"
            }
            let settings = try cvr.getSimplifiedSettings("ReadBarcodes_Default")
            settings.barcodeSettings?.barcodeFormatIds =
                DynamsoftCaptureVisionBundle.BarcodeFormat(rawValue: BenchmarkConfig.dynamsoftPDF417)
            if !profile.usesPDF417Template {
                settings.barcodeSettings?.localizationModes =
                    profile.localizationModes.map { NSNumber(value: $0) }
            }
            settings.barcodeSettings?.scaleDownThreshold = profile.scaleDownThreshold
            let ok = try cvr.updateSettings("ReadBarcodes_Default", settings: settings)
            let readBack = try cvr.getSimplifiedSettings("ReadBarcodes_Default")
            let modes = (readBack.barcodeSettings?.localizationModes as? [NSNumber])?
                .map { $0.intValue } ?? []
            activeSettingsDescription = "ok=\(ok) modes=\(modes) thr=\(readBack.barcodeSettings?.scaleDownThreshold ?? -1)"
            activeProfile = profile
            return true
        } catch {
            activeSettingsDescription = "error=\(error.localizedDescription)"
            print("Dynamsoft profile error: \(error.localizedDescription)")
            return false
        }
    }

    func detectBarcodes(in image: UIImage) async throws -> [BarcodeInfo] {
        // The image is decoded exactly as received. Downscaling is the SDK's own
        // `scaleDownThreshold` template parameter, so no caller ever has to
        // prepare the bitmap and no resize cost hides outside the measurement.
        switch inputMode {
        case .uiImage:
            let result = cvr.captureFromImage(image, templateName: activeTemplateName)
            return parseResult(result, imageSize: image.size)
        case .bgrBytes:
            // Hand the SDK a plain BGR byte matrix - the same shape a desktop
            // runner passes as a cv2 ndarray - instead of letting it convert the
            // UIImage. SDK settings are identical, so any change in read rate
            // can only come from the transfer path.
            guard let data = Self.bgrImageData(from: image) else {
                throw DetectionError.invalidImage
            }
            let result = cvr.captureFromBuffer(data, templateName: activeTemplateName)
            return parseResult(result, imageSize: image.size)
        }
    }

    /// Packs the image into an 8-bits-per-channel BGR buffer, matching the
    /// channel order OpenCV hands the SDK on desktop.
    private static func bgrImageData(from image: UIImage) -> ImageData? {
        guard let cgImage = image.cgImage else { return nil }
        let w = cgImage.width, h = cgImage.height
        guard w > 0, h > 0 else { return nil }
        let stride = w * 3
        // Core Graphics on iOS only gives a fast path for 32bpp textures, so render
        // into BGRA and then strip alpha into a packed BGR matrix.
        let bgraStride = w * 4
        var bgra = [UInt8](repeating: 0, count: bgraStride * h)
        let space = CGColorSpaceCreateDeviceRGB()
        let ok: Bool = bgra.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(
                data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                bytesPerRow: bgraStride, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                    | CGBitmapInfo.byteOrder32Little.rawValue) else { return false }
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else {
            print("bgrBytes: CGContext creation failed (\(w)x\(h), stride \(bgraStride))")
            return nil
        }
        var bgr = [UInt8](repeating: 0, count: stride * h)
        bgra.withUnsafeBufferPointer { src in
            bgr.withUnsafeMutableBufferPointer { dst in
                for y in 0..<h {
                    let s = y * bgraStride, d = y * stride
                    var si = s, di = d
                    for _ in 0..<w {
                        dst[di]     = src[si]      // B
                        dst[di + 1] = src[si + 1]  // G
                        dst[di + 2] = src[si + 2]  // R
                        si += 4; di += 3
                    }
                }
            }
        }
        return ImageData(bytes: Data(bgr), width: UInt(w), height: UInt(h),
                         stride: UInt(stride), format: .BGR888, orientation: 0, tag: nil)
    }

    /// `ReadBarcodes_Default` for every profile except the ones that load their
    /// own template in `applyProfile`.
    private var activeTemplateName: String {
        if activeProfile.usesPDF417Template { return "ReadPDF417_Tuned" }
        if activeProfile == .pyReadRate { return "ReadBarcodes_ReadRateFirst" }
        // The Python default chain also names its capture template ReadBarcodes_Default.
        return "ReadBarcodes_Default"
    }

    func detectBarcodes(in pixelBuffer: CVPixelBuffer) async throws -> [BarcodeInfo] {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = CIContext.shared.createCGImage(ciImage, from: ciImage.extent) else {
            throw DetectionError.invalidImage
        }
        return try await detectBarcodes(in: UIImage(cgImage: cgImage))
    }

    private func parseResult(_ result: CapturedResult, imageSize: CGSize) -> [BarcodeInfo] {
        guard let items = result.decodedBarcodesResult?.items else { return [] }
        return items.map { item in
            // DSQuadrilateral exposes a pre-computed boundingRect — no need to iterate points.
            let bounds: CGRect? = {
                guard imageSize.width > 0, imageSize.height > 0 else { return nil }
                let br = item.location.boundingRect
                return CGRect(
                    x: br.minX / imageSize.width,
                    y: br.minY / imageSize.height,
                    width: br.width / imageSize.width,
                    height: br.height / imageSize.height)
            }()
            return BarcodeInfo(format: item.formatString ?? "", text: item.text ?? "", decodeTimeMs: 0, normalizedBounds: bounds)
        }
    }
}

#else

class DynamsoftBarcodeDetector: BarcodeDetector {
    private(set) var activeProfile: BenchmarkConfig.DynamsoftProfile = .full
    private(set) var activeSettingsDescription: String = "unavailable"
    init(pdf417Profile: Bool = false) {}
    @discardableResult
    func applyProfile(_ profile: BenchmarkConfig.DynamsoftProfile) -> Bool { false }
    func detectBarcodes(in image: UIImage) async throws -> [BarcodeInfo] {
        throw DetectionError.notInitialized
    }
    func detectBarcodes(in pixelBuffer: CVPixelBuffer) async throws -> [BarcodeInfo] {
        throw DetectionError.notInitialized
    }
}

#endif

// MARK: - MLKit Barcode Detector

#if canImport(MLKitBarcodeScanning)
import MLKitBarcodeScanning
import MLKitVision

class MLKitBarcodeDetector: BarcodeDetector {

    private let scanner: MLKitBarcodeScanning.BarcodeScanner
    private let pdf417Profile: Bool

    init(pdf417Profile: Bool = false) {
        self.pdf417Profile = pdf417Profile
        // MLKBarcodeFormatPDF417 = 0x0800 (MLKBarcodeScannerOptions.h).
        let pdf417Formats = MLKitBarcodeScanning.BarcodeFormat(rawValue: 0x0800)
        let restricted = pdf417Profile
        let options = BarcodeScannerOptions(formats: restricted ? pdf417Formats : .all)
        scanner = MLKitBarcodeScanning.BarcodeScanner.barcodeScanner(options: options)
    }

    func detectBarcodes(in image: UIImage) async throws -> [BarcodeInfo] {
        let visionImage = VisionImage(image: image)
        visionImage.orientation = image.imageOrientation
        let imgW = image.size.width
        let imgH = image.size.height
        return try await withCheckedThrowingContinuation { continuation in
            scanner.process(visionImage) { [weak self] barcodes, error in
                guard let self = self else {
                    continuation.resume(returning: [])
                    return
                }
                if let error = error {
                    continuation.resume(throwing: DetectionError.detectionFailed(error.localizedDescription))
                    return
                }
                let results = (barcodes ?? []).map { barcode -> BarcodeInfo in
                    var bounds: CGRect?
                    if imgW > 0 && imgH > 0 {
                        let f = barcode.frame
                        bounds = CGRect(x: f.minX / imgW, y: f.minY / imgH,
                                        width: f.width / imgW, height: f.height / imgH)
                    }
                    return BarcodeInfo(
                        format: self.mapFormat(barcode.format),
                        text: barcode.rawValue ?? barcode.displayValue ?? "",
                        decodeTimeMs: 0,
                        normalizedBounds: bounds
                    )
                }
                continuation.resume(returning: results)
            }
        }
    }

    func detectBarcodes(in pixelBuffer: CVPixelBuffer) async throws -> [BarcodeInfo] {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = CIContext.shared.createCGImage(ciImage, from: ciImage.extent) else {
            throw DetectionError.invalidImage
        }
        return try await detectBarcodes(in: UIImage(cgImage: cgImage))
    }

    private func mapFormat(_ format: MLKitBarcodeScanning.BarcodeFormat) -> String {
        if format.contains(.qrCode)    { return "QR_CODE" }
        if format.contains(.code128)   { return "CODE_128" }
        if format.contains(.code39)    { return "CODE_39" }
        if format.contains(.code93)    { return "CODE_93" }
        if format.contains(.codaBar)   { return "CODABAR" }
        if format.contains(.dataMatrix){ return "DATA_MATRIX" }
        if format.contains(.EAN13)     { return "EAN_13" }
        if format.contains(.EAN8)      { return "EAN_8" }
        if format.contains(.ITF)       { return "ITF" }
        if format.contains(.UPCA)      { return "UPC_A" }
        if format.contains(.UPCE)      { return "UPC_E" }
        if format.contains(.PDF417)    { return "PDF417" }
        if format.contains(.aztec)     { return "AZTEC" }
        return "UNKNOWN"
    }
}

#else

class MLKitBarcodeDetector: BarcodeDetector {
    init(pdf417Profile: Bool = false) {}
    func detectBarcodes(in image: UIImage) async throws -> [BarcodeInfo] {
        throw DetectionError.notInitialized
    }
    func detectBarcodes(in pixelBuffer: CVPixelBuffer) async throws -> [BarcodeInfo] {
        throw DetectionError.notInitialized
    }
}

#endif

// MARK: - Apple Vision Barcode Detector
class VisionBarcodeDetector: BarcodeDetector {
    private let pdf417Profile: Bool

    init(pdf417Profile: Bool = false) {
        self.pdf417Profile = pdf417Profile
    }

    func detectBarcodes(in image: UIImage) async throws -> [BarcodeInfo] {
        guard let cgImage = image.cgImage else {
            throw DetectionError.invalidImage
        }
        
        return try await withCheckedThrowingContinuation { continuation in
            let request = VNDetectBarcodesRequest { request, error in
                if let error = error {
                    continuation.resume(throwing: DetectionError.detectionFailed(error.localizedDescription))
                    return
                }
                
                guard let results = request.results as? [VNBarcodeObservation] else {
                    continuation.resume(returning: [])
                    return
                }
                
                let barcodes = results.map { observation -> BarcodeInfo in
                    let format = self.mapSymbology(observation.symbology)
                    let text = observation.payloadStringValue ?? ""
                    // boundingBox origin is bottom-left; flip Y for top-left screen coords
                    let bb = observation.boundingBox
                    let bounds = CGRect(x: bb.minX, y: 1.0 - bb.maxY, width: bb.width, height: bb.height)
                    return BarcodeInfo(format: format, text: text, decodeTimeMs: 0, normalizedBounds: bounds)
                }
                
                continuation.resume(returning: barcodes)
            }
            
            // Request all supported barcode types
            request.symbologies = pdf417Profile ? [.pdf417] : [
                .qr,
                .code128,
                .code39,
                .code93,
                .ean8,
                .ean13,
                .upce,
                .pdf417,
                .aztec,
                .dataMatrix,
                .codabar,
                .itf14
            ]
            
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: DetectionError.detectionFailed(error.localizedDescription))
            }
        }
    }
    
    func detectBarcodes(in pixelBuffer: CVPixelBuffer) async throws -> [BarcodeInfo] {
        return try await withCheckedThrowingContinuation { continuation in
            let request = VNDetectBarcodesRequest { request, error in
                if let error = error {
                    continuation.resume(throwing: DetectionError.detectionFailed(error.localizedDescription))
                    return
                }
                
                guard let results = request.results as? [VNBarcodeObservation] else {
                    continuation.resume(returning: [])
                    return
                }
                
                let barcodes = results.map { observation -> BarcodeInfo in
                    let format = self.mapSymbology(observation.symbology)
                    let text = observation.payloadStringValue ?? ""
                    // boundingBox origin is bottom-left; flip Y for top-left screen coords
                    let bb = observation.boundingBox
                    let bounds = CGRect(x: bb.minX, y: 1.0 - bb.maxY, width: bb.width, height: bb.height)
                    return BarcodeInfo(format: format, text: text, decodeTimeMs: 0, normalizedBounds: bounds)
                }
                
                continuation.resume(returning: barcodes)
            }
            
            request.symbologies = pdf417Profile ? [.pdf417] : [
                .qr,
                .code128,
                .code39,
                .code93,
                .ean8,
                .ean13,
                .upce,
                .pdf417,
                .aztec,
                .dataMatrix,
                .codabar,
                .itf14
            ]
            
            let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:])
            
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: DetectionError.detectionFailed(error.localizedDescription))
            }
        }
    }
    
    private func mapSymbology(_ symbology: VNBarcodeSymbology) -> String {
        switch symbology {
        case .qr:
            return "QR_CODE"
        case .code128:
            return "CODE_128"
        case .code39:
            return "CODE_39"
        case .code93:
            return "CODE_93"
        case .ean8:
            return "EAN_8"
        case .ean13:
            return "EAN_13"
        case .upce:
            return "UPC_E"
        case .pdf417:
            return "PDF417"
        case .aztec:
            return "AZTEC"
        case .dataMatrix:
            return "DATA_MATRIX"
        case .codabar:
            return "CODABAR"
        case .itf14:
            return "ITF"
        default:
            return "UNKNOWN"
        }
    }
}

// MARK: - ZXing-CPP Barcode Detector

#if canImport(ZXingCpp)
import ZXingCpp
import CoreVideo

class ZXingCppBarcodeDetector: BarcodeDetector {

    private let reader: ZXIBarcodeReader
    private let pdf417Profile: Bool

    /// `options` mirrors the C++ runner in `datasets-from-dynamsoft/synthetic-benchmark`:
    /// all formats, try harder / rotate / invert / downscale, local-average binarizer,
    /// plain text, and a symbol cap instead of the wrapper's default of 255.
    init(maxNumberOfSymbols: Int = BenchmarkConfig.zxingMaxSymbols, pdf417Profile: Bool = false) {
        self.pdf417Profile = pdf417Profile
        let options = ZXIReaderOptions()
        options.formats = pdf417Profile
            ? [NSNumber(value: ZXIFormat.PDF_417.rawValue)]
            : BenchmarkConfig.zxingFormats.map { NSNumber(value: $0.rawValue) }
        options.tryHarder = true
        options.tryRotate = true
        options.tryInvert = true
        options.tryDownscale = true
        options.isPure = false
        options.binarizer = .localAverage
        options.maxNumberOfSymbols = maxNumberOfSymbols
        options.eanAddOnSymbol = .read
        options.textMode = .plain
        reader = ZXIBarcodeReader(options: options)
    }

    func detectBarcodes(in image: UIImage) async throws -> [BarcodeInfo] {
        guard let cgImage = image.cgImage else {
            throw DetectionError.invalidImage
        }
        let results = try reader.read(cgImage)
        return map(results, width: cgImage.width, height: cgImage.height)
    }

    func detectBarcodes(in pixelBuffer: CVPixelBuffer) async throws -> [BarcodeInfo] {
        let results = try reader.read(pixelBuffer)
        return map(results, width: CVPixelBufferGetWidth(pixelBuffer), height: CVPixelBufferGetHeight(pixelBuffer))
    }

    private func map(_ results: [ZXIResult], width: Int, height: Int) -> [BarcodeInfo] {
        return results.map { r in
            var bounds: CGRect?
            if width > 0 && height > 0 {
                let pos = r.position
                let xs = [pos.topLeft.x, pos.topRight.x, pos.bottomRight.x, pos.bottomLeft.x]
                let ys = [pos.topLeft.y, pos.topRight.y, pos.bottomRight.y, pos.bottomLeft.y]
                if let minX = xs.min(), let maxX = xs.max(),
                   let minY = ys.min(), let maxY = ys.max() {
                    bounds = CGRect(
                        x: CGFloat(minX) / CGFloat(width),
                        y: CGFloat(minY) / CGFloat(height),
                        width: CGFloat(maxX - minX) / CGFloat(width),
                        height: CGFloat(maxY - minY) / CGFloat(height)
                    )
                }
            }
            return BarcodeInfo(format: mapFormat(r.format), text: r.text, decodeTimeMs: 0, normalizedBounds: bounds)
        }
    }

    // ZXIFormat is an unscoped C NS_ENUM, so the cases import unchanged. Switching
    // on the cases instead of rawValue keeps this mapping valid across zxing-cpp
    // releases - 3.x inserted Telepen and split the DataBar variants, which moved
    // every constant after them.
    private func mapFormat(_ format: ZXIFormat) -> String {
        switch format {
        case .AZTEC:        return "AZTEC"
        case .CODABAR:      return "CODABAR"
        case .CODE_39:      return "CODE_39"
        case .CODE_93:      return "CODE_93"
        case .CODE_128:     return "CODE_128"
        case .DATA_BAR:     return "DATA_BAR"
        case .DATA_BAR_EXPANDED:          return "DATA_BAR_EXPANDED"
        case .DATA_BAR_STACKED:           return "DATA_BAR_STACKED"
        case .DATA_BAR_EXPANDED_STACKED:  return "DATA_BAR_EXPANDED_STACKED"
        case .DATA_BAR_LIMITED:           return "DATA_BAR_LIMITED"
        case .DATA_MATRIX:  return "DATA_MATRIX"
        case .DX_FILM_EDGE: return "DX_FILM_EDGE"
        case .TELEPEN:      return "TELEPEN"
        case .EAN_8:        return "EAN_8"
        case .EAN_13:       return "EAN_13"
        case .ITF:          return "ITF"
        case .MAXICODE:     return "MAXICODE"
        case .PDF_417:      return "PDF_417"
        case .QR_CODE:      return "QR_CODE"
        case .MICRO_QR_CODE: return "MICRO_QR"
        case .RMQR_CODE:    return "RMQR"
        case .UPC_A:        return "UPC_A"
        case .UPC_E:        return "UPC_E"
        default:            return "UNKNOWN"
        }
    }
}

#else

class ZXingCppBarcodeDetector: BarcodeDetector {
    init(maxNumberOfSymbols: Int = BenchmarkConfig.zxingMaxSymbols, pdf417Profile: Bool = false) {}
    func detectBarcodes(in image: UIImage) async throws -> [BarcodeInfo] {
        throw DetectionError.notInitialized
    }
    func detectBarcodes(in pixelBuffer: CVPixelBuffer) async throws -> [BarcodeInfo] {
        throw DetectionError.notInitialized
    }
}

#endif

// MARK: - Video Frame Extractor
class VideoFrameExtractor {
    
    static func extractFrames(from videoURL: URL, interval: Double) async throws -> [UIImage] {
        let asset = AVAsset(url: videoURL)
        let duration = try await asset.load(.duration)
        let durationSeconds = CMTimeGetSeconds(duration)
        
        let imageGenerator = AVAssetImageGenerator(asset: asset)
        imageGenerator.appliesPreferredTrackTransform = true
        imageGenerator.requestedTimeToleranceBefore = .zero
        imageGenerator.requestedTimeToleranceAfter = .zero
        
        var frames: [UIImage] = []
        var currentTime: Double = 0
        
        while currentTime < durationSeconds {
            let cmTime = CMTime(seconds: currentTime, preferredTimescale: 600)
            
            do {
                let cgImage = try imageGenerator.copyCGImage(at: cmTime, actualTime: nil)
                let image = UIImage(cgImage: cgImage)
                frames.append(image)
            } catch {
                print("Failed to extract frame at \(currentTime)s: \(error)")
            }
            
            currentTime += interval
        }
        
        return frames
    }
}
