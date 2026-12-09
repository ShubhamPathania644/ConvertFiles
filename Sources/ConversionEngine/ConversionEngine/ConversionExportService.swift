import Foundation

/// Moves finished outputs from the private workspace to their destination.
/// Never overwrites: name clashes become "Name (2).ext".
public enum ConversionExportService {
    /// Delivers one job's files. A single file goes straight into `directory`;
    /// several files (e.g. one image per page) go into a new subfolder named `folderName`.
    public static func deliver(_ files: [URL], to directory: URL, folderName: String) throws -> [URL] {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDir), isDir.boolValue else {
            throw ConversionError.fileNotFound(directory.lastPathComponent)
        }
        guard fm.isWritableFile(atPath: directory.path) else {
            throw ConversionError.permissionDenied(directory.lastPathComponent)
        }
        let total = files.reduce(Int64(0)) { $0 + FileChecks.size(of: $1) }
        try FileChecks.requireSpace(total, at: directory)

        var target = directory
        if files.count > 1 {
            target = FileNaming.uniqueURL(in: directory, name: TempWorkspace.sanitize(folderName))
            do {
                try fm.createDirectory(at: target, withIntermediateDirectories: false)
            } catch {
                throw ConversionError.wrap(error, fileName: directory.lastPathComponent)
            }
        }
        var delivered: [URL] = []
        for file in files {
            let destination = FileNaming.uniqueURL(in: target, name: file.lastPathComponent)
            do {
                try fm.moveItem(at: file, to: destination)
            } catch {
                throw ConversionError.wrap(error, fileName: destination.lastPathComponent)
            }
            delivered.append(destination)
        }
        return delivered
    }
}
