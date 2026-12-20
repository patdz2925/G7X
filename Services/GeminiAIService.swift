import CoreGraphics
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

struct GeminiEditSuggestion: Sendable {
    let parameters: EditParameters
    let summary: String
}

enum GeminiAIError: LocalizedError, Sendable {
    case missingAPIKey
    case previewEncodingFailed
    case noInternet
    case rateLimited
    case invalidAPIKey
    case serverError(Int, String)
    case malformedResponse

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            "No Gemini API key configured. Add your key in Settings to use AI Suggest."
        case .previewEncodingFailed:
            "Could not prepare a downscaled preview image."
        case .noInternet:
            "You appear to be offline. Check your internet connection — all manual tools and EXIF presets still work offline."
        case .rateLimited:
            "Gemini API rate limit reached (HTTP 429). Wait a moment and try again."
        case .invalidAPIKey:
            "Gemini rejected the API key. Double-check your key in Settings."
        case .serverError(let code, let detail):
            "Gemini API error (HTTP \(code)): \(detail)"
        case .malformedResponse:
            "Gemini returned an unexpected response format. Try again."
        }
    }
}

/// Optional AI assistant that sends ONLY a downscaled 768px preview JPEG (never the original file or GPS metadata)
/// to Gemini and maps returned JSON slider adjustments onto the editable Core Image parameter stack.
enum GeminiAIService {
    private struct RawSliderPayload: Decodable {
        var exposure: Double?
        var contrast: Double?
        var highlights: Double?
        var shadows: Double?
        var whites: Double?
        var blacks: Double?
        var temperature: Double?
        var tint: Double?
        var vibrance: Double?
        var saturation: Double?
        var sharpness: Double?
        var clarity: Double?
        var luminanceNoiseReduction: Double?
        var colorNoiseReduction: Double?
        var vignette: Double?
        var fade: Double?
        var summary: String?
    }

    private struct GenerateContentResponse: Decodable {
        struct Candidate: Decodable {
            struct Content: Decodable {
                struct Part: Decodable {
                    var text: String?
                }
                var parts: [Part]?
            }
            var content: Content?
        }
        var candidates: [Candidate]?
    }

    /// Downscales `cgImage` to max 768px on the long edge and encodes stripped JPEG bytes (no EXIF/GPS attached).
    static func encodePrivacySafePreview(from cgImage: CGImage, maxDimension: CGFloat = 768) throws -> Data {
        let srcW = CGFloat(cgImage.width)
        let srcH = CGFloat(cgImage.height)
        guard srcW > 0, srcH > 0 else { throw GeminiAIError.previewEncodingFailed }

        let scale = min(1.0, maxDimension / max(srcW, srcH))
        let dstW = max(1, Int((srcW * scale).rounded()))
        let dstH = max(1, Int((srcH * scale).rounded()))

        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: dstW,
                  height: dstH,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: srgb,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              )
        else {
            throw GeminiAIError.previewEncodingFailed
        }

        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
        guard let scaledCG = ctx.makeImage() else {
            throw GeminiAIError.previewEncodingFailed
        }

        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw GeminiAIError.previewEncodingFailed
        }
        let opts: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.78]
        CGImageDestinationAddImage(dest, scaledCG, opts as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw GeminiAIError.previewEncodingFailed
        }
        return mutableData as Data
    }

    static func requestSliderSuggestion(
        unprocessedPreviewCGImage: CGImage,
        exif: ExifMetadata,
        preservingGeometryFrom current: EditParameters
    ) async throws -> GeminiEditSuggestion {
        let apiKey = KeychainHelper.loadGeminiAPIKey().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else {
            throw GeminiAIError.missingAPIKey
        }

        let jpegBytes = try encodePrivacySafePreview(from: unprocessedPreviewCGImage, maxDimension: 768)
        let base64Image = jpegBytes.base64EncodedString()

        let cameraContext = """
        Camera: \(exif.cameraModel ?? "Canon PowerShot G7 X Mark III") (1.0-inch sensor), \
        Format: \(exif.formatBadge), \(exif.formattedISO), \(exif.formattedShutter), \
        \(exif.formattedAperture), \(exif.formattedEquivalentFocalLength).
        """

        let prompt = """
        You are an expert Canon G7 X Mark III photo colorist. Analyze this downscaled preview and camera metadata:
        \(cameraContext)
        Return ONLY a JSON object with tasteful non-destructive photo editing slider values in these exact ranges:
        {
          "exposure": number (-2.0 to 2.0, EV stops, 0 is neutral),
          "contrast": number (-60 to 60, 0 is neutral),
          "highlights": number (-80 to 40, negative recovers bright highlights),
          "shadows": number (-40 to 80, positive lifts dark shadows),
          "whites": number (-40 to 40),
          "blacks": number (-40 to 40),
          "temperature": number (-50 to 50, positive warms, negative cools),
          "tint": number (-35 to 35, positive magenta, negative green),
          "vibrance": number (-30 to 50),
          "saturation": number (-30 to 30),
          "sharpness": number (0 to 55),
          "clarity": number (-25 to 35),
          "luminanceNoiseReduction": number (0 to 85, increase if ISO >= 1600),
          "colorNoiseReduction": number (0 to 90, increase if ISO >= 1600),
          "vignette": number (-35 to 15, negative gently darkens corners),
          "fade": number (0 to 25),
          "summary": "short 1-sentence reason for these edits"
        }
        """

        let requestBody: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        ["text": prompt],
                        [
                            "inline_data": [
                                "mime_type": "image/jpeg",
                                "data": base64Image,
                            ]
                        ],
                    ]
                ]
            ],
            "generationConfig": [
                "responseMimeType": "application/json",
                "temperature": 0.25,
            ],
        ]

        let bodyData = try JSONSerialization.data(withJSONObject: requestBody)
        let endpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent")!

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = bodyData

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let urlError as URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .cannotFindHost, .dnsLookupFailed:
                throw GeminiAIError.noInternet
            default:
                throw GeminiAIError.serverError(urlError.errorCode, urlError.localizedDescription)
            }
        }

        guard let http = response as? HTTPURLResponse else {
            throw GeminiAIError.malformedResponse
        }

        switch http.statusCode {
        case 200..<300:
            break
        case 429:
            throw GeminiAIError.rateLimited
        case 400, 401, 403:
            let msg = String(data: data, encoding: .utf8) ?? ""
            if msg.lowercased().contains("api_key") || msg.lowercased().contains("api key") || http.statusCode != 400 {
                throw GeminiAIError.invalidAPIKey
            }
            throw GeminiAIError.serverError(http.statusCode, "Bad request")
        default:
            throw GeminiAIError.serverError(http.statusCode, HTTPURLResponse.localizedString(forStatusCode: http.statusCode))
        }

        let decoded = try JSONDecoder().decode(GenerateContentResponse.self, from: data)
        guard let rawText = decoded.candidates?.first?.content?.parts?.first?.text else {
            throw GeminiAIError.malformedResponse
        }

        let cleanedJSON = stripMarkdownFences(from: rawText)
        guard let jsonData = cleanedJSON.data(using: .utf8),
              let payload = try? JSONDecoder().decode(RawSliderPayload.self, from: jsonData)
        else {
            throw GeminiAIError.malformedResponse
        }

        var next = EditParameters.neutral
        next.exposure = payload.exposure ?? 0
        next.contrast = payload.contrast ?? 0
        next.highlights = payload.highlights ?? 0
        next.shadows = payload.shadows ?? 0
        next.whites = payload.whites ?? 0
        next.blacks = payload.blacks ?? 0
        next.temperature = payload.temperature ?? 0
        next.tint = payload.tint ?? 0
        next.vibrance = payload.vibrance ?? 0
        next.saturation = payload.saturation ?? 0
        next.sharpness = payload.sharpness ?? 16
        next.clarity = payload.clarity ?? 0
        next.luminanceNoiseReduction = payload.luminanceNoiseReduction ?? 0
        next.colorNoiseReduction = payload.colorNoiseReduction ?? 0
        next.vignette = payload.vignette ?? 0
        next.fade = payload.fade ?? 0

        // Preserve user's crop & orientation
        next.cropAspect = current.cropAspect
        next.cropTranspose = current.cropTranspose
        next.cropRect = current.cropRect
        next.quarterTurns = current.quarterTurns
        next.straightenDegrees = current.straightenDegrees
        next.flipHorizontal = current.flipHorizontal
        next.flipVertical = current.flipVertical

        return GeminiEditSuggestion(
            parameters: next.clamped(),
            summary: payload.summary ?? "Applied Gemini starting sliders."
        )
    }

    private static func stripMarkdownFences(from text: String) -> String {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("```") {
            if let firstNewline = trimmed.firstIndex(of: "\n") {
                trimmed = String(trimmed[trimmed.index(after: firstNewline)...])
            }
            if trimmed.hasSuffix("```") {
                trimmed = String(trimmed.dropLast(3))
            }
        }
        return trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
