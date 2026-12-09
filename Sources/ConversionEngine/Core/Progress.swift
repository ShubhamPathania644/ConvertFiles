import Foundation

/// Reports fractional progress (0...1). Called from background threads.
public typealias ProgressHandler = @Sendable (Double) -> Void

enum Work {
    /// Throws `ConversionError.cancelled` if the surrounding Task was cancelled.
    /// Services call this between pages so long jobs stop promptly.
    static func checkCancellation() throws {
        if Task.isCancelled { throw ConversionError.cancelled }
    }

    static func report(_ progress: ProgressHandler?, _ done: Int, of total: Int) {
        guard let progress, total > 0 else { return }
        progress(min(1, Double(done) / Double(total)))
    }
}
