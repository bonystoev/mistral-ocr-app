import Foundation

/// Ruft POST https://api.mistral.ai/v1/ocr auf (Modell `mistral-ocr-latest`).
/// Die Datei wird als Base64-Data-URI übertragen (Limit serverseitig: 50 MB, 1000 Seiten).
final class OCRClient {
    static let shared = OCRClient()

    private let endpoint = URL(string: "https://api.mistral.ai/v1/ocr")!
    private let model = "mistral-ocr-latest"
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 600
        config.timeoutIntervalForResource = 1800
        self.session = URLSession(configuration: config)
    }

    func process(file: URL, apiKey: String) async throws -> OCRResponse {
        let data = try Data(contentsOf: file)
        let ext = file.pathExtension.lowercased()

        let request: OCRRequest
        if ext == "pdf" {
            let b64 = data.base64EncodedString()
            request = OCRRequest(
                model: model,
                document: .documentURL(url: "data:application/pdf;base64,\(b64)", name: file.lastPathComponent)
            )
        } else if let mime = Self.mimeType(for: ext) {
            let b64 = data.base64EncodedString()
            request = OCRRequest(model: model, document: .imageURL("data:\(mime);base64,\(b64)"))
        } else {
            throw AppError.unsupportedFileType(ext)
        }

        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONEncoder().encode(request)

        let body: Data
        let response: URLResponse
        do {
            (body, response) = try await session.data(for: urlRequest)
        } catch {
            throw AppError.networkError(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw AppError.networkError("Ungültige Antwort des Servers.")
        }
        guard (200..<300).contains(http.statusCode) else {
            var msg = String(data: body, encoding: .utf8) ?? "unbekannter Fehler"
            if let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
               let m = obj["message"] as? String {
                msg = m
            }
            throw AppError.apiError(status: http.statusCode, message: msg)
        }

        let decoded = try JSONDecoder().decode(OCRResponse.self, from: body)
        guard !decoded.pages.isEmpty else { throw AppError.noPages }
        return decoded
    }

    static func mimeType(for ext: String) -> String? {
        switch ext {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "gif": return "image/gif"
        case "bmp": return "image/bmp"
        case "tif", "tiff": return "image/tiff"
        case "heic": return "image/heic"
        case "heif": return "image/heif"
        case "avif": return "image/avif"
        default: return nil
        }
    }
}
