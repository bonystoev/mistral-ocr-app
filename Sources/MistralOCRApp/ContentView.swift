import SwiftUI
import UniformTypeIdentifiers
import AppKit

struct ContentView: View {
    @StateObject private var processor = BatchProcessor()
    @State private var showSettings = false
    @State private var showAddFiles = false
    @State private var showOutputPicker = false
    @State private var selection: UUID?

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 12) {
                dropZone
                controls
                queueList
                progressArea
            }
            .padding()
            .frame(minWidth: 440)

            Divider()

            detailPane
                .frame(minWidth: 400)
        }
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    showSettings = true
                } label: {
                    Label("Einstellungen", systemImage: "gear")
                }
                .help("API-Key verwalten")
            }
        }
        .fileImporter(isPresented: $showAddFiles,
                      allowedContentTypes: [.pdf, .image],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { processor.addFiles(urls) }
        }
        .fileImporter(isPresented: $showOutputPicker,
                      allowedContentTypes: [.folder],
                      allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first {
                processor.options.outputDirectory = url
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }

    // MARK: - Dropzone

    private var dropZone: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8]))
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.08)))
            VStack(spacing: 6) {
                Image(systemName: "doc.badge.plus")
                    .font(.system(size: 32))
                    .foregroundStyle(.secondary)
                Text("PDF oder Bilder hierher ziehen")
                    .font(.headline)
                Button("Dateien auswählen …") { showAddFiles = true }
                    .buttonStyle(.bordered)
            }
        }
        .frame(height: 130)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            var urls: [URL] = []
            let group = DispatchGroup()
            for provider in providers {
                group.enter()
                _ = provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier) { item, _ in
                    defer { group.leave() }
                    if let url = item as? URL {
                        urls.append(url)
                    } else if let data = item as? Data,
                              let url = URL(dataRepresentation: data, relativeTo: nil) {
                        urls.append(url)
                    }
                }
            }
            group.notify(queue: .main) { processor.addFiles(urls) }
            return true
        }
    }

    // MARK: - Steuerung

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("OCR-Engine", selection: $processor.options.engine) {
                ForEach(EngineKind.allCases) { kind in
                    Text(kind.rawValue).tag(kind)
                }
            }
            .help("Mistral API = online (API-Key nötig, kostenpflichtig) · PaddleOCR = lokal & kostenlos (Apache 2.0)")
            Toggle("Markdown speichern (.md)", isOn: $processor.options.saveMarkdown)
            Toggle("Durchsuchbares PDF speichern (.ocr.pdf)", isOn: $processor.options.saveSearchablePDF)
            Toggle("Als PDF/A-2b exportieren", isOn: $processor.options.pdfa)
                .disabled(!processor.options.saveSearchablePDF)
            HStack {
                Button {
                    showOutputPicker = true
                } label: {
                    Label(outputLabel, systemImage: "folder")
                }
                .help("Zielordner für die Ergebnisse")
                Spacer()
                if processor.isRunning {
                    Button("Abbrechen", role: .cancel) { processor.cancel() }
                } else {
                    Button("OCR starten") { processor.start() }
                        .buttonStyle(.borderedProminent)
                        .disabled(processor.queuedCount == 0)
                }
            }
        }
    }

    private var outputLabel: String {
        processor.options.outputDirectory?.lastPathComponent ?? "Ziel: gleicher Ordner"
    }

    // MARK: - Warteschlange

    private var queueList: some View {
        List(selection: $selection) {
            ForEach(processor.items) { item in
                HStack(spacing: 10) {
                    Image(systemName: statusIcon(item.status))
                        .foregroundStyle(statusColor(item.status))
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.fileName)
                            .lineLimit(1)
                        Text(item.status.rawValue + (item.message.isEmpty ? "" : " — \(item.message)"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .contextMenu {
                    Button("Entfernen", role: .destructive) { processor.remove(item) }
                }
            }
        }
        .overlay {
            if processor.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray").font(.largeTitle).foregroundStyle(.secondary)
                    Text("Keine Dateien — füge PDF- oder Bilddateien per Drag & Drop hinzu.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var progressArea: some View {
        VStack(spacing: 4) {
            if !processor.items.isEmpty {
                ProgressView(value: Double(processor.finishedCount), total: Double(processor.items.count))
                Text("\(processor.finishedCount) / \(processor.items.count) verarbeitet")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if processor.isRunning {
                Text("Batch läuft … Fehler brechen nicht ab, sondern werden pro Datei protokolliert.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Detailansicht

    private var detailPane: some View {
        Group {
            if let item = processor.items.first(where: { $0.id == selection }) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(item.fileName).font(.headline)
                        Spacer()
                        if item.markdown != nil {
                            Button("Markdown kopieren") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(item.markdown ?? "", forType: .string)
                            }
                        }
                        if let pdf = item.outputPDF {
                            Button("PDF im Finder") { NSWorkspace.shared.activateFileViewerSelecting([pdf]) }
                        }
                        if let md = item.outputMD {
                            Button("MD im Finder") { NSWorkspace.shared.activateFileViewerSelecting([md]) }
                        }
                    }
                    if let md = item.markdown {
                        ScrollView {
                            Text(md)
                                .font(.system(.body, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                        }
                        .background(Color(nsColor: .textBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "doc.text.magnifyingglass").font(.largeTitle).foregroundStyle(.secondary)
                            Text(item.message.isEmpty ? "Kein Ergebnis." : item.message)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding()
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "sidebar.left").font(.largeTitle).foregroundStyle(.secondary)
                    Text("Nichts ausgewählt — wähle eine Datei in der Liste, um das OCR-Ergebnis zu sehen.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Status-Helfer

    private func statusIcon(_ status: BatchItem.Status) -> String {
        switch status {
        case .queued: return "tray"
        case .running: return "arrow.triangle.2.circlepath"
        case .done: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        case .cancelled: return "minus.circle.fill"
        }
    }

    private func statusColor(_ status: BatchItem.Status) -> Color {
        switch status {
        case .queued: return .secondary
        case .running: return .blue
        case .done: return .green
        case .failed: return .red
        case .cancelled: return .orange
        }
    }
}
