import Foundation

enum AppError: LocalizedError {
    case missingAPIKey
    case unsupportedFileType(String)
    case apiError(status: Int, message: String)
    case networkError(String)
    case noPages
    case pdfCreationFailed(String)
    case keychainError(OSStatus)
    case engineError(String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Kein Mistral-API-Key gefunden. Bitte in den Einstellungen hinterlegen oder die Umgebungsvariable MISTRAL_API_KEY setzen."
        case .unsupportedFileType(let ext):
            return "Dateityp wird nicht unterstützt: .\(ext)"
        case .apiError(let status, let message):
            return "API-Fehler (HTTP \(status)): \(message)"
        case .networkError(let message):
            return "Netzwerkfehler: \(message)"
        case .noPages:
            return "Die API hat keine Seiten zurückgegeben."
        case .pdfCreationFailed(let message):
            return "PDF konnte nicht erstellt werden: \(message)"
        case .keychainError(let status):
            return "Schlüsselbund-Fehler (OSStatus \(status))."
        case .engineError(let message):
            return "OCR-Engine-Fehler: \(message)"
        }
    }
}
