import Foundation
import CoreGraphics
import CoreText
import PDFKit
import AppKit

/// Ein Textblock mit Position in PDF-Punkten (Ursprung links oben, y von oben — wie die OCR-BBox in Pixeln).
private struct TextBlock {
    let text: String
    let box: CGRect
}

/// Erzeugt ein durchsuchbares „Sandwich-PDF“: Original-Seite als Hintergrundbild +
/// unsichtbarer Textlayer (Rendermode 3), positioniert über die Absatz-Bounding-Boxes
/// aus `include_blocks`. Optional anschließend PDF/A-2b-Metadaten (siehe PDFAEnhancer).
enum SearchablePDFBuilder {

    static func build(sourceFile: URL, response: OCRResponse, output: URL, pdfa: Bool) throws {
        let pages = response.pages.sorted { $0.index < $1.index }
        let backgrounds = try renderBackgrounds(sourceFile: sourceFile, pageCount: pages.count)

        guard let consumer = CGDataConsumer(url: output as CFURL) else {
            throw AppError.pdfCreationFailed("Datei \(output.lastPathComponent) kann nicht zum Schreiben geöffnet werden.")
        }
        var initialBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let pdf = CGContext(consumer: consumer, mediaBox: &initialBox, nil) else {
            throw AppError.pdfCreationFailed("PDF-Kontext konnte nicht erstellt werden.")
        }

        for page in pages {
            let dims = page.dimensions
            let dpi: Double = (dims?.dpi ?? 0) > 0 ? dims!.dpi! : 72.0
            let pxW = dims?.width ?? Double(backgrounds[min(page.index, backgrounds.count - 1)]?.width ?? 0)
            let pxH = dims?.height ?? Double(backgrounds[min(page.index, backgrounds.count - 1)]?.height ?? 0)
            guard pxW > 0, pxH > 0 else {
                throw AppError.pdfCreationFailed("Seite \(page.index): ungültige Abmessungen.")
            }
            let k = 72.0 / dpi
            let pageW = pxW * k
            let pageH = pxH * k

            var mediaBox = CGRect(x: 0, y: 0, width: pageW, height: pageH)
            CGContextBeginPDFPage(pdf, &mediaBox)

            if page.index < backgrounds.count, let bg = backgrounds[page.index] {
                pdf.draw(bg, in: CGRect(x: 0, y: 0, width: pageW, height: pageH))
            }

            let blocks = textBlocks(for: page, pageW: pageW, pageH: pageH, k: k)
            drawInvisibleText(blocks: blocks, in: pdf, pageHeight: pageH)

            CGContextEndPDFPage(pdf)
        }
        CGContextClosePDF(pdf)

        if pdfa {
            let icc = try loadICCProfile()
            try PDFAEnhancer.enhance(pdfAt: output, title: sourceFile.deletingPathExtension().lastPathComponent, iccData: icc)
        }
    }

    // MARK: - Hintergrundbilder

    private static func renderBackgrounds(sourceFile: URL, pageCount: Int) throws -> [CGImage?] {
        if sourceFile.pathExtension.lowercased() == "pdf" {
            guard let doc = PDFDocument(url: sourceFile) else {
                throw AppError.pdfCreationFailed("PDF kann nicht gelesen werden: \(sourceFile.lastPathComponent)")
            }
            var result: [CGImage?] = []
            let count = max(pageCount, doc.pageCount)
            for i in 0..<count {
                if i < doc.pageCount, let page = doc.page(at: i) {
                    result.append(renderPDFPage(page, dpi: 200))
                } else {
                    result.append(nil)
                }
            }
            return result
        }
        guard let src = CGImageSourceCreateWithURL(sourceFile as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw AppError.pdfCreationFailed("Bild kann nicht geladen werden: \(sourceFile.lastPathComponent)")
        }
        return [img]
    }

    private static func renderPDFPage(_ page: PDFPage, dpi: Double) -> CGImage? {
        let box = page.bounds(for: .mediaBox)
        let scale = dpi / 72.0
        let w = max(1, Int(ceil(box.width * scale)))
        let h = max(1, Int(ceil(box.height * scale)))
        guard let colorSpace = CGColorSpaceCreateDeviceRGB(),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: 0, y: box.height)
        ctx.scaleBy(x: 1, y: -1)
        page.draw(with: .mediaBox, to: ctx)
        return ctx.makeImage()
    }

    // MARK: - Textblöcke aus den OCR-Block-Bounding-Boxes

    private static func textBlocks(for page: OCRPage, pageW: Double, pageH: Double, k: Double) -> [TextBlock] {
        var result: [TextBlock] = []
        if let blocks = page.blocks, !blocks.isEmpty {
            for block in blocks {
                let raw: String
                if let t = block.text {
                    raw = t
                } else if let tid = block.tableID,
                          let table = page.tables?.first(where: { $0.id == tid }),
                          let t = table.text {
                    raw = t
                } else {
                    continue // z. B. reine Bild-Blöcke
                }
                guard let bbox = block.boundingBox else { continue }
                let plain = plainText(fromMarkdown: raw)
                if plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                let x = bbox.topLeftX * k
                let y = bbox.topLeftY * k
                let w = max(4, (bbox.bottomRightX - bbox.topLeftX) * k)
                let h = max(4, (bbox.bottomRightY - bbox.topLeftY) * k)
                result.append(TextBlock(text: plain, box: CGRect(x: x, y: y, width: w, height: h)))
            }
        } else {
            // Fallback: ganze Seite als ein Block (damit die PDF trotzdem durchsuchbar ist)
            let plain = plainText(fromMarkdown: page.text)
            if !plain.isEmpty {
                result.append(TextBlock(text: plain, box: CGRect(x: 8, y: 8, width: pageW - 16, height: pageH - 16)))
            }
        }
        return result
    }

    /// Leichtes Markdown-Entfernen für die Textschicht (die .md-Datei bleibt unberührt).
    private static func plainText(fromMarkdown md: String) -> String {
        func regex(_ pattern: String, _ template: String, _ s: String) -> String {
            guard let re = try? NSRegularExpression(pattern: pattern) else { return s }
            return re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
        }
        var out = md
        out = regex(#"!\[[^\]]*\]\([^)]*\)"#, "", out)                 // Bilder
        out = regex(#"\[([^\]]*)\]\([^)]*\)"#, "$1", out)               // Links
        out = regex(#"(?m)^\s*#{1,6}\s*"#, "", out)                     // Überschriften
        out = regex(#"(?m)^\s*>\s?"#, "", out)                          // Zitate
        out = regex(#"(?m)^\s*[-*+]\s+"#, "", out)                      // Listen
        out = regex(#"(?m)^\s*\d+\.\s+"#, "", out)                      // nummerierte Listen
        out = regex(#"(?m)^\s*[-*_]{3,}\s*$"#, "", out)                 // Trennlinien
        out = regex(#"[*_`]{1,3}"#, "", out)                            // Fett/Kursiv/Code
        out = out.replacingOccurrences(of: "|", with: " ")              // Tabellen
        return out
    }

    // MARK: - Unsichtbarer Textlayer

    private static func drawInvisibleText(blocks: [TextBlock], in ctx: CGContext, pageHeight: Double) {
        guard !blocks.isEmpty else { return }
        ctx.saveGState()
        ctx.setTextDrawingMode(.invisible)
        ctx.setFillColor(CGColor(gray: 0, alpha: 0))
        for block in blocks {
            var fontSize = min(72, max(4, block.box.height * 0.72))
            var frame: CTFrame?
            var attr = attributedText(block.text, fontSize: fontSize)
            var attempts = 0
            repeat {
                if let fs = CTFramesetterCreateWithAttributedString(attr as CFAttributedString, nil) {
                    let path = CGPath(rect: CGRect(x: 0, y: 0, width: block.box.width, height: block.box.height), transform: nil)
                    frame = CTFramesetterCreateFrame(fs, CFRangeMake(0, attr.length), path, nil)
                }
                if let frame, CTFrameGetVisibleRange(frame).length >= attr.length { break }
                fontSize = max(4, fontSize * 0.92)
                attr = attributedText(block.text, fontSize: fontSize)
                attempts += 1
            } while attempts < 40 && fontSize > 4

            guard let frame else { continue }
            // y-Flip: Block-Ursprung ist „von oben“, PDF-Koordinaten sind „von unten“
            let topY = pageHeight - block.box.origin.y
            ctx.textMatrix = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: block.box.origin.x, ty: topY)
            CTFrameDraw(frame, ctx)
        }
        ctx.restoreGState()
    }

    private static func attributedText(_ text: String, fontSize: CGFloat) -> NSAttributedString {
        // Systemfont verwenden (kein Base-14-Font): Quartz bettet eine Subset ein -> PDF/A-kompatibel
        let font = NSFont.systemFont(ofSize: fontSize, weight: .regular)
        return NSAttributedString(string: text, attributes: [.font: font])
    }

    // MARK: - ICC-Profil (sRGB) aus den App-Ressourcen

    private static func loadICCProfile() throws -> Data {
        guard let url = Bundle.module.url(forResource: "sRGB", withExtension: "icc") else {
            throw AppError.pdfCreationFailed("Ressource sRGB.icc fehlt im Bundle.")
        }
        return try Data(contentsOf: url)
    }
}
