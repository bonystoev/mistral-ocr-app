import Foundation

struct ProcessOptions: Sendable {
    var engine: EngineKind = .mistral
    var saveMarkdown = true
    var saveSearchablePDF = true
    var pdfa = true
    var outputDirectory: URL? // nil = gleicher Ordner wie die Quelldatei
    var maxConcurrent = 2
}

final class BatchItem: ObservableObject, Identifiable {
    enum Status: String, Sendable {
        case queued = "In Warteschlange"
        case running = "Läuft …"
        case done = "Fertig"
        case failed = "Fehler"
        case cancelled = "Abgebrochen"
    }

    let id = UUID()
    let url: URL
    @Published var status: Status = .queued
    @Published var message = ""
    @Published var markdown: String?
    @Published var outputPDF: URL?
    @Published var outputMD: URL?

    init(url: URL) { self.url = url }

    var fileName: String { url.lastPathComponent }
}

struct BatchResult: Sendable {
    let id: UUID
    let status: BatchItem.Status
    let message: String
    let markdown: String?
    let outputPDF: URL?
    let outputMD: URL?
}

@MainActor
final class BatchProcessor: ObservableObject {
    @Published var items: [BatchItem] = []
    @Published var isRunning = false
    @Published var options = ProcessOptions()

    private var cancelRequested = false

    var queuedCount: Int { items.filter { $0.status == .queued }.count }
    var finishedCount: Int { items.filter { [.done, .failed, .cancelled].contains($0.status) }.count }

    static func isSupported(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ext == "pdf" || OCRClient.mimeType(for: ext) != nil
    }

    func addFiles(_ urls: [URL]) {
        for url in urls where Self.isSupported(url) && !items.contains(where: { $0.url == url }) {
            items.append(BatchItem(url: url))
        }
    }

    func remove(_ item: BatchItem) { items.removeAll { $0.id == item.id } }
    func clearFinished() { items.removeAll { [.done, .failed, .cancelled].contains($0.status) } }

    func start() {
        guard !isRunning, queuedCount > 0 else { return }
        isRunning = true
        Task { await run() }
    }

    func cancel() {
        cancelRequested = true
        for item in items where item.status == .queued { item.status = .cancelled }
    }

    private func run() async {
        cancelRequested = false
        let queue = items.filter { $0.status == .queued }
        let limit = max(1, options.maxConcurrent)
        let opts = options
        var nextIndex = 0
        var active = 0

        await withTaskGroup(of: BatchResult?.self) { group in
            // Jobs auffüllen, bis das Parallelitätslimit erreicht ist
            while nextIndex < queue.count, active < limit, !cancelRequested {
                let item = queue[nextIndex]
                nextIndex += 1
                active += 1
                item.status = .running
                let id = item.id
                let url = item.url
                group.addTask { await Self.processOne(id: id, url: url, options: opts) }
            }
            // Ergebnisse einsammeln und nachschieben
            while active > 0 {
                if let result = await group.next() {
                    active -= 1
                    if let result { apply(result) }
                    while nextIndex < queue.count, active < limit, !cancelRequested {
                        let item = queue[nextIndex]
                        nextIndex += 1
                        active += 1
                        item.status = .running
                        let id = item.id
                        let url = item.url
                        group.addTask { await Self.processOne(id: id, url: url, options: opts) }
                    }
                }
            }
        }
        if cancelRequested {
            for item in items where item.status == .queued { item.status = .cancelled }
        }
        isRunning = false
    }

    private func apply(_ result: BatchResult) {
        guard let item = items.first(where: { $0.id == result.id }) else { return }
        item.status = result.status
        item.message = result.message
        item.markdown = result.markdown
        item.outputPDF = result.outputPDF
        item.outputMD = result.outputMD
    }

    // MARK: - Einzelverarbeitung (läuft neben dem MainActor)

    nonisolated static func processOne(id: UUID, url: URL, options: ProcessOptions) async -> BatchResult {
        let name = url.deletingPathExtension().lastPathComponent
        do {
            let response: OCRResponse
            switch options.engine {
            case .mistral:
                guard let apiKey = KeychainStore.resolveAPIKey() else { throw AppError.missingAPIKey }
                response = try await MistralOCREngine(apiKey: apiKey).process(file: url)
            case .paddle:
                response = try await PaddleOCREngine.shared.process(file: url)
            }
            let markdown = response.pages
                .sorted { $0.index < $1.index }
                .map { $0.text }
                .joined(separator: "\n\n---\n\n")

            let outDir = options.outputDirectory ?? url.deletingLastPathComponent()
            var mdURL: URL?
            var pdfURL: URL?

            if options.saveMarkdown {
                mdURL = outDir.appendingPathComponent(name + ".md")
                try markdown.write(to: mdURL!, atomically: true, encoding: .utf8)
            }
            if options.saveSearchablePDF {
                pdfURL = outDir.appendingPathComponent(name + ".ocr.pdf")
                try SearchablePDFBuilder.build(sourceFile: url, response: response, output: pdfURL!, pdfa: options.pdfa)
            }
            return BatchResult(id: id, status: .done,
                               message: "OK — \(response.pages.count) Seite(n)",
                               markdown: markdown, outputPDF: pdfURL, outputMD: mdURL)
        } catch {
            return BatchResult(id: id, status: .failed,
                               message: error.localizedDescription,
                               markdown: nil, outputPDF: nil, outputMD: nil)
        }
    }
}
