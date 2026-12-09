import Foundation

/// One input file and the password needed to open it (for protected PDFs).
public struct ConversionInput: Sendable, Hashable {
    public var url: URL
    public var password: String?
    public init(url: URL, password: String? = nil) {
        self.url = url
        self.password = password
    }
    public var name: String { url.lastPathComponent }
    public var baseName: String { url.deletingPathExtension().lastPathComponent }
}

/// A unit of work. Usually one input; "combine images" jobs have several.
public struct ConversionJob: Sendable, Hashable {
    public var inputs: [ConversionInput]
    public init(inputs: [ConversionInput]) { self.inputs = inputs }
    public init(_ input: ConversionInput) { self.inputs = [input] }
    public var primary: ConversionInput { inputs[0] }
}

/// What a converter produced, still inside the private workspace.
public struct ConversionOutput: Sendable {
    public var files: [URL]
    /// Things the user should know, e.g. "3 scanned pages were recognized with OCR".
    public var notes: [String]
    public init(files: [URL], notes: [String] = []) {
        self.files = files
        self.notes = notes
    }
}

/// Everything a converter needs besides its input.
public struct ConversionContext: Sendable {
    /// Private directory for this job's output files.
    public let directory: URL
    public let options: ConversionOptions
    public let progress: ProgressHandler
    public let libreOffice: LibreOfficeEngine?

    public init(directory: URL, options: ConversionOptions, progress: @escaping ProgressHandler = { _ in },
                libreOffice: LibreOfficeEngine? = nil) {
        self.directory = directory
        self.options = options
        self.progress = progress
        self.libreOffice = libreOffice
    }

    /// A unique output URL in the job directory.
    public func output(_ name: String) -> URL {
        FileNaming.uniqueURL(in: directory, name: TempWorkspace.sanitize(name))
    }
}

/// The common interface every conversion implements. Adding a format means
/// writing one `Converter` and registering it in `ConverterRegistry`.
public protocol Converter: Sendable {
    func convert(_ job: ConversionJob, context: ConversionContext) async throws -> ConversionOutput
}

/// Maps each conversion to its converter.
public enum ConverterRegistry {
    public static func converter(for kind: ConversionKind) -> Converter {
        switch kind {
        case .pdfToJPG: return PDFToImageService(format: .jpeg)
        case .pdfToPNG: return PDFToImageService(format: .png)
        case .pdfToTIFF: return PDFToImageService(format: .tiff)
        case .pdfToText: return PDFToTextService()
        case .pdfToWord: return PDFToWordService()
        case .pdfToExcel: return PDFToExcelService()
        case .pdfToPowerPoint: return PDFToPowerPointService()
        case .pdfToHTML: return PDFToHTMLService()
        case .jpgToPDF, .pngToPDF, .heicToPDF, .tiffToPDF: return ImageToPDFService()
        case .wordToPDF: return WordToPDFService()
        case .excelToPDF: return ExcelToPDFService()
        case .powerPointToPDF: return PowerPointToPDFService()
        case .htmlToPDF: return HTMLToPDFService()
        case .textToPDF: return TextToPDFService()
        case .rtfToPDF: return RTFToPDFService()
        }
    }
}
