import AppKit
import Vision

enum OCRError: LocalizedError {
    case cancelled
    case imageLoadFailed
    case noTextDetected

    var errorDescription: String? {
        switch self {
        case .cancelled: return "已取消截图"
        case .imageLoadFailed: return "读取截图失败"
        case .noTextDetected: return "未在选区中识别到文字"
        }
    }
}

enum ScreenshotOCRService {
    /// Launches macOS native interactive area screenshot and runs offline Apple Vision OCR.
    static func captureAndRecognize() async throws -> String {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("litetrans_ocr_\(UUID().uuidString).png")

        defer {
            try? FileManager.default.removeItem(at: tempURL)
        }

        let captured = try await runScreenCapture(outputPath: tempURL.path)
        guard captured, FileManager.default.fileExists(atPath: tempURL.path) else {
            throw OCRError.cancelled
        }

        guard let nsImage = NSImage(contentsOf: tempURL),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw OCRError.imageLoadFailed
        }

        return try await recognizeText(in: cgImage)
    }

    private static func runScreenCapture(outputPath: String) async throws -> Bool {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            // -i interactive selection, -r do not add drop shadow, -x silent capture
            process.arguments = ["-i", "-r", "-x", outputPath]
            process.terminationHandler = { proc in
                continuation.resume(returning: proc.terminationStatus == 0)
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    private static func recognizeText(in cgImage: CGImage) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest { req, err in
                    if let err {
                        continuation.resume(throwing: err)
                        return
                    }
                    guard let observations = req.results as? [VNRecognizedTextObservation], !observations.isEmpty else {
                        continuation.resume(throwing: OCRError.noTextDetected)
                        return
                    }
                    let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                    let merged = mergeOCRLines(lines)
                    if merged.isEmpty {
                        continuation.resume(throwing: OCRError.noTextDetected)
                    } else {
                        continuation.resume(returning: merged)
                    }
                }
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR", "fr-FR", "de-DE", "es-ES"]
                if #available(macOS 13.0, *) {
                    request.automaticallyDetectsLanguage = true
                }

                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Intelligently joins wrapped lines while preserving paragraphs.
    private static func mergeOCRLines(_ lines: [String]) -> String {
        var result = ""
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            if result.isEmpty {
                result = line
                continue
            }
            let lastChar = result.last!
            let endsParagraph = ".?!。？！:：".contains(lastChar)
            if endsParagraph {
                result += "\n" + line
            } else if lastChar == "-" {
                result.removeLast()
                result += line
            } else if lastChar.isASCII && (line.first?.isASCII ?? false) {
                result += " " + line
            } else {
                result += line
            }
        }
        return result
    }
}
