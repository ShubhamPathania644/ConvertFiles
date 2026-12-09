import SwiftUI
import ConversionEngine

/// Only the settings that affect the chosen conversion.
struct OptionsSections: View {
    let kind: ConversionKind
    @Binding var options: ConversionOptions
    let fileCount: Int
    let libreOffice: LibreOfficeEngine?

    var body: some View {
        switch kind {
        case .pdfToJPG, .pdfToPNG, .pdfToTIFF:
            Section("Image") {
                Picker("Resolution", selection: $options.dpi) {
                    ForEach(AppSettings.resolutions, id: \.self) { Text(Self.resolutionTitle($0)).tag($0) }
                }
                if kind == .pdfToJPG {
                    QualitySlider(quality: $options.imageQuality)
                }
                Text(kind == .pdfToTIFF ? "One lossless TIFF per page." : "One image per page.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            pageRange
        case .pdfToWord:
            Section("Content") {
                ocrPicker
                Toggle("Detect tables", isOn: $options.detectTables)
                Toggle("Include images", isOn: $options.includeImages)
                Toggle("Keep page breaks", isOn: $options.keepPageBreaks)
            }
            pageRange
            reconstructionNote
        case .pdfToExcel:
            Section("Content") {
                ocrPicker
                Picker("Sheets", selection: $options.sheetLayout) {
                    ForEach(SheetLayout.allCases) { Text($0.title).tag($0) }
                }
                Text("Text lines become rows; aligned columns become cells. Plain numbers are stored as numbers.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            pageRange
        case .pdfToPowerPoint:
            Section("Content") {
                ocrPicker
                Toggle("Include images", isOn: $options.includeImages)
                Text("Each page becomes a slide with editable text boxes in their original positions.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            pageRange
        case .pdfToHTML:
            Section("Content") {
                Picker("Layout", selection: $options.htmlLayout) {
                    ForEach(HTMLLayout.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(options.htmlLayout == .exact
                     ? "Text and images are placed exactly as on the PDF pages."
                     : "Headings, paragraphs, and tables that adapt to the window width.")
                    .font(.caption).foregroundStyle(.secondary)
                ocrPicker
                Toggle("Include images", isOn: $options.includeImages)
                if options.htmlLayout == .reflowable {
                    Toggle("Detect tables", isOn: $options.detectTables)
                }
            }
            pageRange
        case .pdfToText:
            Section("Content") {
                ocrPicker
                Toggle("Mark where each page starts", isOn: $options.includePageMarkers)
            }
            pageRange
        case .jpgToPDF, .pngToPDF, .heicToPDF, .tiffToPDF:
            Section("Page") {
                Picker("Page size", selection: $options.pageSize) {
                    ForEach(PageSizeOption.allCases) { Text($0.title).tag($0) }
                }
                if options.pageSize != .fitImage {
                    Picker("Orientation", selection: $options.orientation) {
                        ForEach(PageOrientation.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Image placement", selection: $options.scaling) {
                        ForEach(ImageScaling.allCases) { Text($0.title).tag($0) }
                    }
                }
                marginPicker($options.margin, choices: [0, 18, 36, 72])
            }
            if fileCount > 1 {
                Section("Output") {
                    Toggle("Combine into one PDF", isOn: $options.combineImages)
                    Text(options.combineImages
                         ? "Images become pages in list order. Drag files to reorder."
                         : "Each image becomes its own PDF.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        case .wordToPDF:
            Section("Engine") {
                if libreOffice != nil {
                    Toggle("Use LibreOffice", isOn: $options.preferLibreOfficeForWord)
                    Text(options.preferLibreOfficeForWord
                         ? "Full layout: images, headers, footers, and page setup from the document."
                         : "Built-in macOS reader: text, basic formatting, and simple tables only.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Using the built-in macOS reader: text, basic formatting, and simple tables. Images, headers, footers, and complex layouts may be missing. See Settings ▸ Office Engine for full fidelity.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if libreOffice == nil || !options.preferLibreOfficeForWord {
                paperSection
            }
        case .excelToPDF:
            Section("Layout") {
                Toggle("Fit each sheet on one page", isOn: $options.excelFitSheetToPage)
                Text(options.excelFitSheetToPage
                     ? "Each sheet is scaled to a single page."
                     : "Uses the print setup saved in the workbook.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        case .powerPointToPDF:
            Section("Layout") {
                Text("Each slide becomes one page at the presentation's slide size. No settings are needed.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        case .htmlToPDF:
            paperSection
            Section("Web Content") {
                Toggle("Print backgrounds", isOn: $options.printBackgrounds)
                Toggle("Load images and styles from the internet", isOn: $options.loadRemoteContent)
                Text(options.loadRemoteContent
                     ? "Linked resources will be downloaded from their websites during conversion."
                     : "Off: nothing is downloaded. Only files next to the HTML page are used.")
                    .font(.caption).foregroundStyle(options.loadRemoteContent ? .orange : .secondary)
            }
        case .textToPDF:
            paperSection
            Section("Text") {
                Stepper(value: $options.fontSize, in: 8...24, step: 1) {
                    LabeledContent("Font size", value: "\(Int(options.fontSize)) pt")
                }
            }
        case .rtfToPDF:
            paperSection
        }
    }

    // MARK: Pieces

    private var ocrPicker: some View {
        Picker("Text recognition (OCR)", selection: $options.ocr) {
            ForEach(OCRMode.allCases) { Text($0.title).tag($0) }
        }
        .help("Recognizes text on scanned pages using Apple Vision, entirely on this Mac.")
    }

    private var pageRange: some View {
        Section("Pages") {
            TextField("Pages", text: Binding(get: { options.pageRange ?? "" },
                                             set: { options.pageRange = $0.isEmpty ? nil : $0 }),
                      prompt: Text("All pages"))
            Text("For example: 1-3, 5, 8-10").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var reconstructionNote: some View {
        Section {
            Label("Headings, paragraphs, and tables are rebuilt from the PDF layout. Complex designs may need touch-ups.",
                  systemImage: "info.circle")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var paperSection: some View {
        Section("Page") {
            Picker("Page size", selection: $options.paperSize) {
                ForEach(PageSizeOption.paperSizes) { Text($0.title).tag($0) }
            }
            marginPicker($options.documentMargin, choices: [36, 54, 72])
        }
    }

    private func marginPicker(_ value: Binding<Double>, choices: [Double]) -> some View {
        Picker("Margins", selection: value) {
            ForEach(choices, id: \.self) { Text(Self.marginTitle($0)).tag($0) }
        }
    }

    static func marginTitle(_ points: Double) -> String {
        switch points {
        case 0: return "None"
        case ..<20: return "Small"
        case ..<40: return "Narrow (0.5 in)"
        case ..<60: return "Normal (0.75 in)"
        default: return "Wide (1 in)"
        }
    }

    static func resolutionTitle(_ dpi: Int) -> String {
        switch dpi {
        case 72: return "72 dpi (screen)"
        case 150: return "150 dpi (standard)"
        case 300: return "300 dpi (print)"
        default: return "\(dpi) dpi (high detail)"
        }
    }
}

struct QualitySlider: View {
    @Binding var quality: Double

    var body: some View {
        LabeledContent("Quality") {
            HStack {
                Slider(value: $quality, in: 0.3...1, step: 0.05)
                Text(Format.percent(quality)).font(.caption.monospacedDigit()).frame(width: 36, alignment: .trailing)
            }
        }
    }
}

enum LibreOfficeInfo {
    static let downloadURL = URL(string: "https://www.libreoffice.org/download/download-libreoffice/")!
    /// Licence files copied into the app by Scripts/bundle_libreoffice.sh.
    static var bundledNotices: URL? {
        let url = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/Acknowledgements/LibreOffice/README.txt")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
