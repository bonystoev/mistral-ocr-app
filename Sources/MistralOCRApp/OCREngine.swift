import Foundation

/// Wählbare OCR-Engine der App.
enum EngineKind: String, CaseIterable, Sendable, Identifiable {
    case mistral = "Mistral API (online, kostenpflichtig)"
    case paddle = "PaddleOCR (lokal, Open Source)"
    var id: String { rawValue }
}

/// Einheitliche Schnittstelle: Datei rein, OCRResponse raus (gleiches Modell für beide Engines).
protocol OCREngine {
    func process(file: URL) async throws -> OCRResponse
}

/// Mistral OCR API (https://api.mistral.ai/v1/ocr).
struct MistralOCREngine: OCREngine {
    let apiKey: String

    func process(file: URL) async throws -> OCRResponse {
        try await OCRClient.shared.process(file: file, apiKey: apiKey)
    }
}

/// Lokales PaddleOCR (Apache 2.0) über die gebündelte Python-Bridge `paddle_bridge.py`.
/// Voraussetzung auf dem Mac: python3 -m pip install --user paddleocr pypdfium2 paddlepaddle
final class PaddleOCREngine: OCREngine {
    static let shared = PaddleOCREngine()

    func process(file: URL) async throws -> OCRResponse {
        guard let script = Bundle.module.url(forResource: "paddle_bridge", withExtension: "py") else {
            throw AppError.engineError("paddle_bridge.py fehlt im App-Bundle.")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", script.path, file.path]
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        try process.run()

        // stderr parallel lesen (Deadlock vermeiden), stdout bis EOF
        let sem = DispatchSemaphore(value: 0)
        var errData = Data()
        DispatchQueue.global(qos: .userInitiated).async {
            errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            sem.signal()
        }
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        sem.wait()

        guard process.terminationStatus == 0 else {
            let err = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "unbekannt"
            throw AppError.engineError("PaddleOCR-Bridge fehlgeschlagen (Exit \(process.terminationStatus)): \(err)")
        }
        guard !outData.isEmpty else {
            let err = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw AppError.engineError("PaddleOCR lieferte keine JSON-Ausgabe. stderr: \(err)")
        }
        do {
            return try JSONDecoder().decode(OCRResponse.self, from: outData)
        } catch {
            throw AppError.engineError("PaddleOCR-JSON konnte nicht dekodiert werden: \(error.localizedDescription)")
        }
    }
}
