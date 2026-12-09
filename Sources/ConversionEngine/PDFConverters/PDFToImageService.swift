import Foundation
import PDFKit
import UniformTypeIdentifiers

public enum ImageFormat: String, CaseIterable, Sendable, Codable, Identifiable {
    case jpeg, png, tiff
    public var id: String { rawValue }
    public var title: String { self == .jpeg ? "JPG" : rawValue.uppercased() }
    public var fileExtension: String { self == .jpeg ? "jpg" : rawValue }
    public var utType: UTType {
        switch self {
        case .jpeg: return .jpeg
        case .png: return .png
        case .tiff: return .tiff
        }
    }
}

/// PDF → JPG / PNG / TIFF: renders each selected page to an image file.
public struct PDFToImageService: Converter {
    public let format: ImageFormat
    public init(format: ImageFormat) { self.format = format }

    public func convert(_ job: ConversionJob, context: ConversionContext) async throws -> ConversionOutput {
        let o = context.options
        guard (36...1200).contains(o.dpi) else {
            throw ConversionError.invalidOption("Choose a resolution between 36 and 1200 DPI.")
        }
        let input = job.primary
        let document = try PDFLoader.open(input.url, password: input.password)
        let indexes = try PageSelection.indexes(o.pageRange, pageCount: document.pageCount)
        try FileChecks.requireSpace(FileChecks.size(of: input.url), at: context.directory)
        let digits = String(document.pageCount).count
        var outputs: [URL] = []
        for (position, index) in indexes.enumerated() {
            try Work.checkCancellation()
            guard let page = document.page(at: index) else { throw ConversionError.renderFailed(page: index + 1) }
            try autoreleasepool {
                let image = try PageRenderer.image(of: page, dpi: CGFloat(o.dpi), pageNumber: index + 1)
                let name = document.pageCount == 1
                    ? "\(input.baseName).\(format.fileExtension)"
                    : "\(input.baseName)-page-\(FileNaming.padded(index + 1, digits: digits)).\(format.fileExtension)"
                let url = context.output(name)
                try ImageEncoding.write(image, to: url, type: format.utType,
                                        quality: format == .jpeg ? CGFloat(o.imageQuality) : nil)
                outputs.append(url)
            }
            context.progress(Double(position + 1) / Double(indexes.count))
        }
        return ConversionOutput(files: outputs)
    }
}
