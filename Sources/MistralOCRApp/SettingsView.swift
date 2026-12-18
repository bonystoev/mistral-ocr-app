import SwiftUI

struct SettingsView: View {
    @State private var apiKey = ""
    @State private var message = ""
    @State private var keySource = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Mistral API-Key").font(.headline)

            SecureField("sk-…", text: $apiKey)
                .textFieldStyle(.roundedBorder)

            HStack {
                Button("Im Schlüsselbund speichern") {
                    do {
                        try KeychainStore.save(apiKey.trimmingCharacters(in: .whitespacesAndNewlines))
                        message = "Im macOS-Schlüsselbund gespeichert."
                    } catch {
                        message = error.localizedDescription
                    }
                    refreshSource()
                }
                Button("Löschen") {
                    KeychainStore.delete()
                    apiKey = ""
                    message = "Aus dem Schlüsselbund entfernt."
                    refreshSource()
                }
                Spacer()
                Button("Fertig") { dismiss() }
                    .buttonStyle(.borderedProminent)
            }

            Text(keySource)
                .font(.caption)
                .foregroundStyle(.secondary)
            if !message.isEmpty {
                Text(message).font(.caption).foregroundStyle(.green)
            }

            Divider()

            Text("Der Key wird ausschließlich lokal im macOS-Schlüsselbund gespeichert und nur an api.mistral.ai gesendet. "
                 + "Alternativ die Umgebungsvariable MISTRAL_API_KEY setzen (z. B. in der Scheme-Umgebung).")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Modell: mistral-ocr-latest · Endpoint: POST https://api.mistral.ai/v1/ocr · include_blocks: true")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Key erstellen: https://console.mistral.ai → API Keys. Dokumente werden zur Verarbeitung an die Mistral-API übertragen (auf Org-Ebene ist Zero Data Retention verfügbar).")
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            Text("Offline-Modus: PaddleOCR (lokal, Open Source, Apache 2.0)").font(.headline)
            Text("Voraussetzung einmalig im Terminal:  python3 -m pip install --user paddleocr pypdfium2 paddlepaddle\n"
                 + "Beim ersten Lauf werden die Modelle (~100 MB) automatisch geladen. Engine oben auf „PaddleOCR (lokal)“ stellen — es wird kein API-Key benötigt. Große PDFs laufen auf der CPU und dauern entsprechend länger.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(width: 520)
        .onAppear {
            if let key = KeychainStore.load() { apiKey = key }
            refreshSource()
        }
    }

    private func refreshSource() {
        if KeychainStore.hasKey() {
            keySource = "Key-Quelle: macOS-Schlüsselbund"
        } else if ProcessInfo.processInfo.environment["MISTRAL_API_KEY"] != nil {
            keySource = "Key-Quelle: Umgebungsvariable MISTRAL_API_KEY"
        } else {
            keySource = "Kein Key hinterlegt — ohne Key kann keine OCR durchgeführt werden."
        }
    }
}
