import Foundation

/// Validates inputs, plans batch jobs, and runs converters one at a time.
public struct ConversionManager: Sendable {
    public let libreOffice: LibreOfficeEngine?

    public init(libreOffice: LibreOfficeEngine? = LibreOfficeEngine.locate()) {
        self.libreOffice = libreOffice
    }

    /// Checks that `url` can be used for `kind` before any work starts.
    /// Returns nil when valid, or a user-facing reason.
    public func validationProblem(_ url: URL, for kind: ConversionKind) -> String? {
        let format = DocumentFormat.detect(url)
        // Image → PDF accepts every image type, so a mix of photos can become one PDF.
        let accepted = kind.isImageInput ? format.map(DocumentFormat.imageFormats.contains) ?? false : format == kind.source
        guard accepted else {
            return "“\(url.lastPathComponent)” isn't a \(kind.source.title) file."
        }
        do { try FileChecks.requireReadableFile(url) } catch {
            return ConversionError.wrap(error).localizedDescription
        }
        if FileChecks.size(of: url) == 0 { return "“\(url.lastPathComponent)” is empty." }
        return nil
    }

    /// Whether the engine `kind` needs is available.
    public func engineProblem(for kind: ConversionKind) -> ConversionError? {
        if kind.requiresLibreOffice && libreOffice == nil {
            return .engineMissing(engine: "LibreOffice", needed: kind.title)
        }
        return nil
    }

    /// Splits a batch into jobs: one per file, except combined image → PDF jobs.
    public func plan(_ inputs: [ConversionInput], kind: ConversionKind, options: ConversionOptions) -> [ConversionJob] {
        if kind.isImageInput && options.combineImages && inputs.count > 1 {
            return [ConversionJob(inputs: inputs)]
        }
        return inputs.map { ConversionJob($0) }
    }

    /// Runs one job into `directory`, verifying that every output file exists and isn't empty.
    public func run(
        _ job: ConversionJob,
        kind: ConversionKind,
        options: ConversionOptions,
        in directory: URL,
        progress: @escaping ProgressHandler
    ) async throws -> ConversionOutput {
        if let problem = engineProblem(for: kind) { throw problem }
        let context = ConversionContext(directory: directory, options: options, progress: progress, libreOffice: libreOffice)
        do {
            let output = try await ConverterRegistry.converter(for: kind).convert(job, context: context)
            try Task.checkCancellation()
            guard !output.files.isEmpty, output.files.allSatisfy({ FileChecks.size(of: $0) > 0 }) else {
                throw ConversionError.conversionFailed(name: job.primary.name, reason: "No output was produced.")
            }
            progress(1)
            return output
        } catch {
            throw ConversionError.wrap(error, fileName: job.primary.name)
        }
    }
}
