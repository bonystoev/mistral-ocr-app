import Foundation

/// Ergänzt ein von Quartz erzeugtes PDF per **inkrementellem PDF-Update** um die
/// für PDF/A-2b nötigen Katalog-Einträge:
///   - /Metadata  : XMP mit `pdfaid:part=2`, `pdfaid:conformance=B`
///   - /OutputIntents : GTS_PDFA1 mit eingebettetem sRGB-ICC-Profil
///   - /ID im Trailer
/// (Quartz selbst kann kein XMP/OutputIntent schreiben.)
enum PDFAEnhancer {

    static func enhance(pdfAt url: URL, title: String, iccData: Data) throws {
        var data = try Data(contentsOf: url)
        guard let s = String(data: data, encoding: .isoLatin1) else {
            throw AppError.pdfCreationFailed("PDF ist nicht als Latin1 lesbar.")
        }

        // alten startxref-Wert finden
        guard let sxRange = s.range(of: "startxref", options: .backwards) else {
            throw AppError.pdfCreationFailed("startxref nicht gefunden.")
        }
        let afterSX = s[s.index(sxRange.upperBound)...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard let oldXref = Int(afterSX.components(separatedBy: .whitespaces).first ?? "") else {
            throw AppError.pdfCreationFailed("startxref-Wert nicht lesbar.")
        }

        // /Root und /Info aus dem Trailer (letzte 8 KB)
        let tail = String(s.suffix(8192))
        let rootNum = try intGroup(#"/Root\s+(\d+)\s+0\s+R"#, in: tail)
        let infoNum = try? intGroup(#"/Info\s+(\d+)\s+0\s+R"#, in: tail)

        // höchste vorhandene Objektnummer
        var maxObj = 0
        for m in matches(#"(\d+)\s+0\s+obj"#, in: s) {
            if let n = Int(m) { maxObj = max(maxObj, n) }
        }
        guard maxObj > 0 else { throw AppError.pdfCreationFailed("Keine PDF-Objekte gefunden.") }

        // originales Katalog-Objekt kopieren
        guard let catStart = s.range(of: "\(rootNum) 0 obj") else {
            throw AppError.pdfCreationFailed("Katalog-Objekt \(rootNum) nicht gefunden.")
        }
        let rest = s[catStart.upperBound...]
        guard let endObj = rest.range(of: "endobj") else {
            throw AppError.pdfCreationFailed("Katalog-Objekt nicht abgeschlossen.")
        }
        var catDict = String(rest[..<endObj.lowerBound])

        let xmpNum = maxObj + 1
        let iccNum = maxObj + 2
        let oiNum = maxObj + 3

        let xmp = xmpMetadata(title: title)
        guard let xmpData = xmp.data(using: .utf8) else {
            throw AppError.pdfCreationFailed("XMP nicht kodierbar.")
        }

        // Update-Puffer mit neuen/ersetzten Objekten
        var update = Data()
        var offsets: [Int: Int] = [:]
        func appendObject(_ num: Int, _ body: Data) {
            offsets[num] = data.count + update.count
            update.append(Data("\(num) 0 obj\n".utf8))
            update.append(body)
            update.append(Data("\nendobj\n".utf8))
        }

        appendObject(xmpNum, Data("<< /Type /Metadata /Subtype /XML /Length \(xmpData.count) >>\nstream\n".utf8)
                     + xmpData + Data("\nendstream".utf8))
        appendObject(iccNum, Data("<< /N 3 /Length \(iccData.count) >>\nstream\n".utf8)
                     + iccData + Data("\nendstream".utf8))
        appendObject(oiNum, Data("<< /Type /OutputIntent /S /GTS_PDFA1 /OutputConditionIdentifier (sRGB IEC61966-2.1) /Info (sRGB IEC61966-2.1) /DestOutputProfile \(iccNum) 0 R >>".utf8))

        // Katalog um /Metadata und /OutputIntents erweitern
        guard let closeRange = catDict.range(of: ">>", options: .backwards) else {
            throw AppError.pdfCreationFailed("Katalog-Dict ohne '>>' gefunden.")
        }
        catDict.insert(contentsOf: " /Metadata \(xmpNum) 0 R /OutputIntents [ \(oiNum) 0 R ]", at: closeRange.lowerBound)
        appendObject(rootNum, Data(catDict.data(using: .isoLatin1)!))

        // neue xref-Tabelle (nur geänderte/neue Objekte + freier Kopf) und Trailer
        var xref = Data("xref\n0 1\n0000000000 65535 f \n".utf8)
        for num in offsets.keys.sorted() {
            xref.append(Data("\(num) 1\n".utf8))
            xref.append(Data(String(format: "%010d 00000 n \n", offsets[num]!).utf8))
        }

        let idHex = (0..<16).map { _ in String(format: "%02x", Int.random(in: 0...255)) }.joined()
        var trailer = "<< /Size \(max(maxObj, oiNum) + 1) /Root \(rootNum) 0 R"
        if let infoNum { trailer += " /Info \(infoNum) 0 R" }
        trailer += " /Prev \(oldXref) /ID [<\(idHex)> <\(idHex)>] >>"

        let xrefOffset = data.count + update.count
        data.append(update)
        data.append(xref)
        data.append(Data("trailer\n".utf8))
        data.append(Data((trailer + "\n").utf8))
        data.append(Data("startxref\n\(xrefOffset)\n%%EOF\n".utf8))

        try data.write(to: url)
    }

    // MARK: - XMP

    private static func xmpMetadata(title: String) -> String {
        let esc = title.xmlEscaped
        let now = ISO8601DateFormatter().string(from: Date())
        return """
        <?xpacket begin="\u{FEFF}" id="W5M0MpCehiHzreSzNTczkc9d"?>
        <x:xmpmeta xmlns:x="adobe:ns:meta/" x:xmptk="Mistral OCR App">
          <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
            <rdf:Description rdf:about="" xmlns:pdfaid="http://www.aiim.org/pdfa/ns/id/">
              <pdfaid:part>2</pdfaid:part>
              <pdfaid:conformance>B</pdfaid:conformance>
            </rdf:Description>
            <rdf:Description rdf:about="" xmlns:dc="http://purl.org/dc/elements/1.1/">
              <dc:format>application/pdf</dc:format>
              <dc:title><rdf:Alt><rdf:li xml:lang="x-default">\(esc)</rdf:li></rdf:Alt></dc:title>
            </rdf:Description>
            <rdf:Description rdf:about="" xmlns:xmp="http://ns.adobe.com/xap/1.0/">
              <xmp:CreatorTool>Mistral OCR App (macOS)</xmp:CreatorTool>
              <xmp:CreateDate>\(now)</xmp:CreateDate>
              <xmp:ModifyDate>\(now)</xmp:ModifyDate>
            </rdf:Description>
          </rdf:RDF>
        </x:xmpmeta>
        <?xpacket end="w"?>
        """
    }

    // MARK: - Regex-Helfer

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        return re.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    private static func intGroup(_ pattern: String, in text: String) throws -> Int {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.matches(in: text, range: NSRange(text.startIndex..., in: text)).first,
              m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: text),
              let n = Int(text[r]) else {
            throw AppError.pdfCreationFailed("PDF-Trailer-Muster nicht gefunden: \(pattern)")
        }
        return n
    }
}

extension String {
    var xmlEscaped: String {
        var s = self
        for (a, b) in [("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\"", "&quot;"), ("'", "&apos;")] {
            s = s.replacingOccurrences(of: a, with: b)
        }
        return s
    }
}
