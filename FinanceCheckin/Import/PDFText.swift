import Foundation
import PDFKit
import FinanceCore

/// Extracts text from a statement PDF entirely on this Mac (PDFKit, no OCR service).
enum PDFText {
    enum Failure: LocalizedError, Equatable {
        case unreadable, needsPassword, wrongPassword, noText
        var errorDescription: String? {
            switch self {
            case .unreadable: return "This file couldn't be opened as a PDF."
            case .needsPassword: return "This PDF is password-protected."
            case .wrongPassword: return "That password didn't unlock the PDF."
            case .noText: return "This PDF has no selectable text (it may be a scanned image), so it can't be read."
            }
        }
    }

    static func isLocked(_ data: Data) -> Bool {
        PDFDocument(data: data)?.isLocked ?? false
    }

    static func pages(from data: Data, password: String?) throws -> [String] {
        guard let document = PDFDocument(data: data) else { throw Failure.unreadable }
        if document.isLocked {
            guard let password, !password.isEmpty else { throw Failure.needsPassword }
            guard document.unlock(withPassword: password) else { throw Failure.wrongPassword }
        }
        let pages = (0..<document.pageCount).compactMap { document.page(at: $0).map { layoutText(of: $0) } }
        guard pages.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { throw Failure.noText }
        return pages
    }

    /// Page text in visual reading order. PDFKit's own `string` follows the order the PDF was
    /// written in, which for CAS tables can put each column on its own run of lines. Rows are
    /// rebuilt from each character's position instead, with wide gaps marking table cells.
    static func layoutText(of page: PDFPage) -> String {
        guard let raw = page.string, !raw.isEmpty else { return "" }
        let text = raw as NSString
        var glyphs: [LayoutText.Glyph] = []
        glyphs.reserveCapacity(text.length)
        for index in 0..<text.length {
            let unit = text.character(at: index)
            guard let scalar = Unicode.Scalar(unit) else { continue } // half of a surrogate pair
            let bounds = page.characterBounds(at: index)
            guard !bounds.isEmpty else { continue }
            glyphs.append(LayoutText.Glyph(character: Character(scalar),
                                           minX: Double(bounds.minX), minY: Double(bounds.minY),
                                           width: Double(bounds.width), height: Double(bounds.height)))
        }
        let lines = LayoutText.lines(from: glyphs)
        return lines.isEmpty ? raw : lines.joined(separator: "\n")
    }
}
