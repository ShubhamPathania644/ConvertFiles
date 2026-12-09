import Foundation
import AppKit
import WebKit

/// HTML → PDF using WebKit's print engine: real pagination, CSS print rules,
/// selectable text. Remote content (http/https) is blocked unless allowed, so
/// opening a page never contacts the network by default.
public struct HTMLToPDFService: Converter {
    public init() {}

    public func convert(_ job: ConversionJob, context: ConversionContext) async throws -> ConversionOutput {
        let input = job.primary
        try FileChecks.requireReadableFile(input.url)
        let url = context.output("\(input.baseName).pdf")
        context.progress(0.1)
        try await HTMLPrinter.print(input.url, to: url, options: context.options)
        try Work.checkCancellation()
        try PDFVerifier.verify(url)
        var notes: [String] = []
        if !context.options.loadRemoteContent, HTMLPrinter.referencesRemoteContent(input.url) {
            notes.append("This page links to online images or styles, which were not loaded to keep the conversion offline. Turn on “Load online content” to include them.")
        }
        return ConversionOutput(files: [url], notes: notes)
    }
}

@MainActor
final class HTMLPrinter: NSObject, WKNavigationDelegate {
    private var loadContinuation: CheckedContinuation<Void, Error>?
    private var printContinuation: CheckedContinuation<Bool, Never>?

    nonisolated static func referencesRemoteContent(_ url: URL) -> Bool {
        guard let html = try? String(contentsOf: url, encoding: .utf8) else { return false }
        return html.range(of: #"(src|href)\s*=\s*["']?https?://"#, options: [.regularExpression, .caseInsensitive]) != nil
            || html.range(of: #"url\(\s*["']?https?://"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func print(_ input: URL, to output: URL, options: ConversionOptions) async throws {
        try await HTMLPrinter().run(input, to: output, options: options)
    }

    private func run(_ input: URL, to output: URL, options: ConversionOptions) async throws {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.shouldPrintBackgrounds = options.printBackgrounds
        if !options.loadRemoteContent {
            let rules = #"[{"trigger":{"url-filter":"^(https?|wss?|ftp)://"},"action":{"type":"block"}}]"#
            if let list = try? await WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: "ConvertFilesOffline", encodedContentRuleList: rules) {
                configuration.userContentController.add(list)
            }
        }
        let paper = options.paperSize.portraitSize ?? PageSizeOption.a4.portraitSize!
        let webView = WKWebView(frame: NSRect(origin: .zero, size: paper), configuration: configuration)
        webView.navigationDelegate = self
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: paper.width, height: paper.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = webView
        defer { window.contentView = nil; window.close() }

        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            loadContinuation = c
            webView.loadFileURL(input, allowingReadAccessTo: input.deletingLastPathComponent())
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in
                self?.finishLoad(.failure(ConversionError.timedOut(input.lastPathComponent)))
            }
        }
        try Work.checkCancellation()

        let info = NSPrintInfo(dictionary: [.jobSavingURL: output])
        info.jobDisposition = .save
        info.paperSize = paper
        let margin = CGFloat(options.documentMargin)
        info.topMargin = margin; info.bottomMargin = margin; info.leftMargin = margin; info.rightMargin = margin
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        let operation = webView.printOperation(with: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        operation.view?.frame = webView.bounds
        let success = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            printContinuation = c
            operation.runModal(for: window, delegate: self,
                               didRun: #selector(printOperationDidRun(_:success:contextInfo:)), contextInfo: nil)
        }
        guard success, FileManager.default.fileExists(atPath: output.path) else {
            throw ConversionError.conversionFailed(name: input.lastPathComponent, reason: "The page could not be printed to PDF.")
        }
    }

    @objc private func printOperationDidRun(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        printContinuation?.resume(returning: success)
        printContinuation = nil
    }

    private func finishLoad(_ result: Result<Void, Error>) {
        guard let c = loadContinuation else { return }
        loadContinuation = nil
        c.resume(with: result)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finishLoad(.success(()))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finishLoad(.failure(ConversionError.conversionFailed(name: webView.url?.lastPathComponent ?? "page",
                                                              reason: "The HTML could not be loaded.")))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finishLoad(.failure(ConversionError.conversionFailed(name: webView.url?.lastPathComponent ?? "page",
                                                              reason: "The HTML could not be opened.")))
    }
}
