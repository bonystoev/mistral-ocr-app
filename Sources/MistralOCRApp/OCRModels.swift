import Foundation

// MARK: - Request

struct OCRRequest: Encodable {
    let model: String
    let document: DocumentChunk
    let includeImageBase64: Bool = false
    let includeBlocks: Bool = true

    enum CodingKeys: String, CodingKey {
        case model, document
        case includeImageBase64 = "include_image_base64"
        case includeBlocks = "include_blocks"
    }

    enum DocumentChunk: Encodable {
        case imageURL(String)
        case documentURL(url: String, name: String)

        private enum Keys: String, CodingKey {
            case type
            case imageURL = "image_url"
            case documentURL = "document_url"
            case documentName = "document_name"
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: Keys.self)
            switch self {
            case .imageURL(let url):
                try c.encode("image_url", forKey: .type)
                try c.encode(url, forKey: .imageURL)
            case .documentURL(let url, let name):
                try c.encode("document_url", forKey: .type)
                try c.encode(url, forKey: .documentURL)
                try c.encode(name, forKey: .documentName)
            }
        }
    }
}

// MARK: - Response

struct OCRResponse: Decodable {
    let pages: [OCRPage]
    let model: String?
    let usageInfo: UsageInfo?

    enum CodingKeys: String, CodingKey {
        case pages, model
        case usageInfo = "usage_info"
    }
}

struct UsageInfo: Decodable {
    let pagesProcessed: Int?

    enum CodingKeys: String, CodingKey {
        case pagesProcessed = "pages_processed"
    }
}

struct OCRPage: Decodable {
    let index: Int
    let markdown: String?
    let blocks: [OCRBlock]?
    let tables: [OCRTable]?
    let dimensions: OCRDimensions?

    var text: String { markdown ?? "" }
}

struct OCRDimensions: Decodable {
    let dpi: Double?
    let height: Double?
    let width: Double?
}

struct OCRBoundingBox: Decodable {
    let topLeftX: Double
    let topLeftY: Double
    let bottomRightX: Double
    let bottomRightY: Double

    enum CodingKeys: String, CodingKey {
        case topLeftX = "top_left_x"
        case topLeftY = "top_left_y"
        case bottomRightX = "bottom_right_x"
        case bottomRightY = "bottom_right_y"
    }
}

/// Block aus `include_blocks` (Absatz-Level, Lesereihenfolge). Felder je nach Blocktyp optional.
struct OCRBlock: Decodable {
    let type: String?
    let markdown: String?
    let html: String?
    let id: String?
    let tableID: String?
    let boundingBox: OCRBoundingBox?

    enum CodingKeys: String, CodingKey {
        case type, markdown, html, id
        case tableID = "table_id"
        case boundingBox = "bounding_box"
    }

    /// Textinhalt des Blocks (Markdown bevorzugt, sonst HTML ohne Tags). Bilder haben keinen Text.
    var text: String? {
        if let md = markdown, !md.isEmpty { return md }
        if let html = html, !html.isEmpty { return html.removingHTMLTags }
        return nil
    }
}

struct OCRTable: Decodable {
    let id: String
    let markdown: String?
    let html: String?
    let boundingBox: OCRBoundingBox?

    enum CodingKeys: String, CodingKey {
        case id, markdown, html
        case boundingBox = "bounding_box"
    }

    var text: String? {
        if let md = markdown, !md.isEmpty { return md }
        if let html = html, !html.isEmpty { return html.removingHTMLTags }
        return nil
    }
}

// MARK: - Hilfsparser

extension String {
    var removingHTMLTags: String {
        var s = self
        while let r = s.range(of: "<[^>]+>", options: .regularExpression) {
            s.replaceSubrange(r, with: "")
        }
        return s
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }
}
