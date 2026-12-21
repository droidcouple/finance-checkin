import Foundation
import PDFKit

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
        let pages = (0..<document.pageCount).compactMap { document.page(at: $0)?.string }
        guard pages.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { throw Failure.noText }
        return pages
    }
}
