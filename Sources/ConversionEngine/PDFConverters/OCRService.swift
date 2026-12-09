import Foundation
import PDFKit
import Vision

/// On-device text recognition (Apple Vision) for scanned pages. Nothing leaves the Mac.
enum OCRService {
    static func recognizeLines(on page: PDFPage, geometry: PageGeometry, pageNumber: Int) throws -> [TextLine] {
        // Render so the long side is about 3000 px: enough detail for small print.
        let longSide = max(geometry.displaySize.width, geometry.displaySize.height)
        let dpi = min(400, max(150, 3000 / longSide * 72))
        let image = try PageRenderer.image(of: page, dpi: dpi, pageNumber: pageNumber)
        let observations = try recognize(image)
        return lines(from: observations, pageSize: geometry.displaySize)
    }

    static func recognize(_ image: CGImage) throws -> [VNRecognizedTextObservation] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            throw ConversionError.conversionFailed(name: "page", reason: "Text recognition failed.")
        }
        return request.results ?? []
    }

    /// Groups Vision's word/phrase boxes into visual lines; each box becomes a segment.
    static func lines(from observations: [VNRecognizedTextObservation], pageSize: CGSize) -> [TextLine] {
        struct Box { let text: String; let frame: CGRect }
        var boxes: [Box] = observations.compactMap { obs in
            guard let text = obs.topCandidates(1).first?.string.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
            let bb = obs.boundingBox
            let frame = CGRect(x: bb.minX * pageSize.width, y: (1 - bb.maxY) * pageSize.height,
                               width: bb.width * pageSize.width, height: bb.height * pageSize.height)
            return Box(text: text, frame: frame)
        }
        boxes.sort { $0.frame.midY < $1.frame.midY }

        var groups: [[Box]] = []
        for box in boxes {
            if let last = groups.last?.last {
                let overlap = min(last.frame.maxY, box.frame.maxY) - max(last.frame.minY, box.frame.minY)
                if overlap > 0.5 * min(last.frame.height, box.frame.height) {
                    groups[groups.count - 1].append(box)
                    continue
                }
            }
            groups.append([box])
        }
        return groups.map { group in
            let sorted = group.sorted { $0.frame.minX < $1.frame.minX }
            let frame = sorted.dropFirst().reduce(sorted[0].frame) { $0.union($1.frame) }
            let size = max(4, (frame.height * 0.8).rounded())
            let text = sorted.map(\.text).joined(separator: " ")
            return TextLine(
                runs: [StyledRun(text: text, fontFamily: "Helvetica", fontSize: size)],
                frame: frame,
                segments: sorted.map { TextSegment(text: $0.text, frame: $0.frame) }
            )
        }
    }
}
