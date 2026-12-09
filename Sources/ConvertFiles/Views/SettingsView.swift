import SwiftUI
import ConversionEngine

struct SettingsView: View {
    @Environment(AppState.self) private var app
    @State private var confirmingClear = false
    @State private var confirmingReset = false

    var body: some View {
        @Bindable var settings = app.settings
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $settings.appearance) {
                    ForEach(Appearance.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section("Saving") {
                Picker("Save converted files to", selection: $settings.destinationMode) {
                    ForEach(DestinationMode.allCases) { Text($0.title).tag($0) }
                }
                LabeledContent("Default export folder") {
                    HStack {
                        Text(Format.path(settings.exportFolder)).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle).help(settings.exportFolder.path)
                        Button("Choose…") {
                            if let folder = FilePanels.chooseFolder(message: "Choose the default folder for converted files",
                                                                    startingAt: settings.exportFolder) {
                                settings.exportFolder = folder
                            }
                        }
                    }
                }
                Text("Existing files are never overwritten: a number is added instead, like “Report (2).docx”.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Defaults for PDF to Images") {
                Picker("Resolution", selection: $settings.dpi) {
                    ForEach(AppSettings.resolutions, id: \.self) { Text(OptionsSections.resolutionTitle($0)).tag($0) }
                }
                QualitySlider(quality: $settings.imageQuality)
                Text("JPG quality. PNG and TIFF are always lossless.").font(.caption).foregroundStyle(.secondary)
            }

            Section("Defaults for Creating PDFs") {
                Picker("Page size for documents", selection: $settings.documentPageSize) {
                    ForEach(PageSizeOption.paperSizes) { Text($0.title).tag($0) }
                }
                Picker("Page size for images", selection: $settings.imagePageSize) {
                    ForEach(PageSizeOption.allCases) { Text($0.title).tag($0) }
                }
            }

            Section("Conversion Preferences") {
                Picker("Text recognition (OCR)", selection: $settings.ocr) {
                    ForEach(OCRMode.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Detect tables in PDFs", isOn: $settings.detectTables)
                Toggle("Use LibreOffice for Word files when installed", isOn: $settings.preferLibreOfficeForWord)
            }

            libreOfficeSection

            Section("History") {
                Toggle("Keep a list of recent conversions", isOn: $settings.keepHistory)
                LabeledContent("Entries", value: "\(app.history.entries.count)")
                Button("Clear History…", role: .destructive) { confirmingClear = true }
                    .disabled(app.history.entries.isEmpty)
            }

            Section("Privacy") {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    privacyLine("lock.shield", "Every conversion runs on this Mac. Files are never uploaded.")
                    privacyLine("person.crop.circle.badge.xmark", "No account, no analytics, no tracking.")
                    privacyLine("text.viewfinder", "Text recognition uses Apple Vision on-device.")
                    privacyLine("trash", "Working files are kept in a private temporary folder and deleted after each conversion and when the app quits.")
                    privacyLine("clock", "History stores only names, formats, dates, and locations — never file contents.")
                    privacyLine("network", "Internet is used only if you turn on “Load images and styles from the internet” for an HTML conversion, or click a download link.")
                }
                .font(.callout)
            }

            Section("About") {
                HStack(spacing: Theme.Spacing.m) {
                    AppLogo(size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ConvertFiles").font(.headline)
                        Text("PDF to and from everyday formats, on your Mac.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Version", value: Self.version)
                LabeledContent("Requires", value: "macOS 14 or later")
                Text("Built with Apple PDFKit, Core Graphics, ImageIO, Vision, and WebKit. DOCX, XLSX, and PPTX files are written by ConvertFiles itself; Word, Excel, and PowerPoint files are read by the built-in LibreOffice engine.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Restore Default Settings…") { confirmingReset = true }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .navigationTitle("Settings")
        .confirmationDialog("Clear all conversion history?", isPresented: $confirmingClear) {
            Button("Clear History", role: .destructive) { app.history.clear() }
        } message: {
            Text("Your files are not touched.")
        }
        .confirmationDialog("Restore default settings?", isPresented: $confirmingReset) {
            Button("Restore Defaults", role: .destructive) {
                app.settings.resetToDefaults()
                app.refreshLibreOffice()
            }
        } message: {
            Text("History is kept.")
        }
    }

    private var libreOfficeSection: some View {
        Section {
            if let engine = app.libreOffice {
                LabeledContent("Status") {
                    Label(engine.isBundled ? "Built in" : "Installed", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                if let version = engine.version { LabeledContent("Version", value: version) }
                if engine.isBundled {
                    Text("Included with ConvertFiles and runs in the background, without appearing in the Dock.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    LabeledContent("Location") {
                        Text(Format.path(engine.appBundle)).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
            } else {
                LabeledContent("Status") {
                    Label("Not available", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                Text("This build doesn't include LibreOffice. It's needed for Excel to PDF and PowerPoint to PDF, and gives full-fidelity Word to PDF. Everything else works without it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if app.libreOffice?.isBundled != true {
                HStack {
                    if app.libreOffice == nil {
                        Button("Download LibreOffice…") { NSWorkspace.shared.open(LibreOfficeInfo.downloadURL) }
                            .help("Opens libreoffice.org in your web browser")
                    }
                    Button("Locate…") {
                        if let url = FilePanels.chooseApplication() {
                            app.settings.libreOfficePath = url.path
                            app.refreshLibreOffice()
                            if app.libreOffice == nil {
                                app.alert = "“\(url.lastPathComponent)” isn't LibreOffice. Choose LibreOffice.app."
                                app.settings.libreOfficePath = ""
                            }
                        }
                    }
                    Button("Check Again") { app.refreshLibreOffice() }
                }
            }
            if let notices = LibreOfficeInfo.bundledNotices {
                Button("View LibreOffice License…") { FilePanels.reveal([notices]) }
            }
        } header: {
            Text("Office Engine (LibreOffice)")
        } footer: {
            Text("LibreOffice is free, open-source software by The Document Foundation, licensed under the Mozilla Public License 2.0. ConvertFiles runs it as a separate background process, offline, with a temporary profile.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func privacyLine(_ symbol: String, _ text: String) -> some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: {
            Image(systemName: symbol).foregroundStyle(Theme.Palette.green)
        }
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "Development build"
        let build = info?["CFBundleVersion"] as? String
        return build.map { "\(short) (\($0))" } ?? short
    }
}
