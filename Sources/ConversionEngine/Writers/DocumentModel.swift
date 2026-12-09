import Foundation
import CoreGraphics

/// A run of text with uniform styling.
public struct StyledRun: Sendable, Equatable {
    public var text: String
    public var fontFamily: String
    public var fontSize: CGFloat
    public var bold: Bool
    public var italic: Bool
    /// "RRGGBB"
    public var colorHex: String

    public init(text: String, fontFamily: String = "Helvetica", fontSize: CGFloat = 11,
                bold: Bool = false, italic: Bool = false, colorHex: String = "000000") {
        self.text = text
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.bold = bold
        self.italic = italic
        self.colorHex = colorHex
    }

    func sameStyle(as other: StyledRun) -> Bool {
        fontFamily == other.fontFamily && abs(fontSize - other.fontSize) < 0.25 && bold == other.bold
            && italic == other.italic && colorHex == other.colorHex
    }
}

/// An image ready to embed in an Office or HTML document.
public struct EmbeddedImage: Sendable, Equatable {
    public enum Kind: String, Sendable { case png, jpeg }
    public var data: Data
    public var kind: Kind
    public var pixelSize: CGSize

    public var mimeType: String { kind == .png ? "image/png" : "image/jpeg" }
    public var fileExtension: String { kind == .png ? "png" : "jpeg" }
}

public enum ParagraphRole: Sendable, Equatable { case body, heading1, heading2 }
public enum ParagraphAlignment: Sendable, Equatable { case left, center, right }

/// Flowing-document content shared by the Word and reflowable-HTML writers.
public enum DocumentBlock: Sendable, Equatable {
    case paragraph(runs: [StyledRun], role: ParagraphRole, alignment: ParagraphAlignment)
    /// Rows of cell text; `columnWidths` in points; `headerRow` styles the first row bold.
    case table(rows: [[String]], columnWidths: [CGFloat], headerRow: Bool)
    case image(EmbeddedImage, size: CGSize)
    case pageBreak
}
