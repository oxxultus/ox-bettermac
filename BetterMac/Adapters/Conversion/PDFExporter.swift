import AppKit
import CoreGraphics
import PDFKit

enum PaperSize: String, CaseIterable {
    case a4 = "A4", letter = "Letter"

    var size: CGSize {
        self == .a4 ? CGSize(width: 595.28, height: 841.89) : CGSize(width: 612, height: 792)
    }
}

enum PDFExporter {
    static func baseName(_ name: String) throws -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        let base = trimmed.lowercased().hasSuffix(".pdf") ? String(trimmed.dropLast(4)) : trimmed
        guard !base.trimmingCharacters(in: .whitespaces).isEmpty,
              base != ".", base != "..", base.utf8.count <= 240,
              base.rangeOfCharacter(from: .controlCharacters.union(CharacterSet(charactersIn: "/:"))) == nil
        else { throw ConversionError.tool("파일 이름을 짧게 입력하고 / 또는 : 문자를 빼세요.") }
        return base
    }

    static func export(_ urls: [URL], in folder: URL, paper: PaperSize = .a4,
                       pages: String? = nil, engine: OfficeEngine = .embedded, outputName: String = "",
                       progress: (Int) -> Void = { _ in }) throws -> URL {
        try Task.checkCancellation()
        let selection = try FileSelection(urls)
        guard folder.isFileURL, let first = urls.first, pages == nil || selection.extracting else {
            throw ConversionError.range
        }
        let name = try baseName(outputName)
        let fm = FileManager.default
        let scratch = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                 appropriateFor: folder, create: true)
        defer { try? fm.removeItem(at: scratch) }
        let temporary = scratch.appendingPathComponent("output.pdf")
        let count: Int
        if urls.count == 1, let renderer = NativeDocument(first) {
            let pdf = try renderer.export(first, in: scratch, engine: engine)
            try fm.moveItem(at: pdf, to: temporary)
            count = CGPDFDocument(temporary as CFURL)?.numberOfPages ?? 0
        } else if selection.extracting && pages == nil {
            // Existing PDFs in mixed per-file jobs are copied byte-for-byte.
            _ = try readable(first)
            try fm.copyItem(at: first, to: temporary)
            count = CGPDFDocument(temporary as CFURL)?.numberOfPages ?? 0
        } else if !selection.kinds.contains(.pdf) && !urls.contains(where: { NativeDocument($0) != nil }) {
            count = try draw(urls, to: temporary, paper: paper, progress: progress)
        } else {
            count = try assemble(urls, to: temporary, scratch: scratch, paper: paper,
                                 pages: pages, engine: engine, progress: progress)
        }
        try Task.checkCancellation()
        guard count > 0, CGPDFDocument(temporary as CFURL)?.numberOfPages == count else { throw ConversionError.save }
        let label = pages != nil ? " 추출" : (urls.count > 1 ? " 외 \(urls.count - 1)개" : "")
        return try ConversionFiles.save(first, suffix: "pdf", folder: folder, label: label, baseName: name) {
            try fm.moveItem(at: temporary, to: $0)
        }
    }

    private static func readable(_ url: URL) throws -> PDFDocument {
        let attrs = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard attrs.isRegularFile == true, attrs.isSymbolicLink != true,
              let document = PDFDocument(url: url), !document.isLocked, document.allowsCopying,
              document.allowsPrinting, document.pageCount > 0 else { throw ConversionError.pdf }
        return document
    }

    // Reuse source pages so text, links, crop boxes and rotation survive assembly.
    private static func assemble(_ urls: [URL], to output: URL, scratch: URL, paper: PaperSize,
                                 pages: String?, engine: OfficeEngine, progress: (Int) -> Void) throws -> Int {
        let result = PDFDocument()
        var sources = [PDFDocument]()
        for (index, url) in urls.enumerated() {
            try Task.checkCancellation()
            progress(index)
            let part: URL
            if let renderer = NativeDocument(url) {
                part = try renderer.export(url, in: scratch, engine: engine)
            } else if FileKind.identify(url) == .pdf {
                part = url
            } else {
                part = scratch.appendingPathComponent("\(index).pdf")
                _ = try draw([url], to: part, paper: paper) { _ in }
            }
            let document = try readable(part)
            sources.append(document)
            for range in try pageRanges(pages, count: document.pageCount) {
                for number in range {
                    try Task.checkCancellation()
                    guard let page = document.page(at: number - 1),
                          !page.bounds(for: .cropBox).isEmpty, !page.bounds(for: .cropBox).isInfinite
                    else { throw ConversionError.pdf }
                    result.insert(page, at: result.pageCount)
                }
            }
        }
        try Task.checkCancellation()
        guard withExtendedLifetime(sources, { result.write(to: output) }) else { throw ConversionError.save }
        return result.pageCount
    }

    // Stream image-only and text jobs without retaining a full batch of decoded images.
    private static func draw(_ urls: [URL], to output: URL, paper: PaperSize,
                             progress: (Int) -> Void) throws -> Int {
        var box = CGRect(origin: .zero, size: paper.size)
        guard let context = CGContext(output as CFURL, mediaBox: &box, nil) else { throw ConversionError.save }
        defer { context.closePDF() }
        var count = 0
        for (index, url) in urls.enumerated() {
            try Task.checkCancellation()
            progress(index)
            count += try autoreleasepool {
                guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    throw ConversionError.unavailable
                }
                switch FileKind.identify(url) {
                case .photo:
                    let image = try PhotoEncoder.decode(url, maxEdge: 3508)
                    let size = image.width > image.height ? CGSize(width: box.height, height: box.width) : box.size
                    begin(context, size: size)
                    let scale = min((size.width - 48) / CGFloat(image.width), (size.height - 48) / CGFloat(image.height))
                    let width = CGFloat(image.width) * scale, height = CGFloat(image.height) * scale
                    context.interpolationQuality = .high
                    context.draw(image, in: CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2,
                                                   width: width, height: height))
                    context.endPDFPage()
                    return 1
                case .document: return try DocumentRenderer.draw(url, into: context, size: paper.size)
                default: throw ConversionError.unsupported(url.lastPathComponent)
                }
            }
        }
        return count
    }

    private static func begin(_ context: CGContext, size: CGSize) {
        var bounds = CGRect(origin: .zero, size: size)
        let data = Data(bytes: &bounds, count: MemoryLayout<CGRect>.size)
        context.beginPDFPage([kCGPDFContextMediaBox: data] as CFDictionary)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(bounds)
    }

    static func pageRanges(_ pages: String?, count: Int) throws -> [ClosedRange<Int>] {
        guard count > 0 else { throw ConversionError.range }
        guard let pages else { return [1...count] }
        var used = IndexSet()
        return try pages.split(separator: ",", omittingEmptySubsequences: false).map { token in
            let ends = token.split(separator: "-", omittingEmptySubsequences: false)
                .map { Int($0.trimmingCharacters(in: .whitespaces)) }
            guard (1...2).contains(ends.count), let start = ends[0], let end = ends[ends.count - 1],
                  start > 0, start <= end, end <= count, !used.intersects(integersIn: start...end) else {
                throw ConversionError.range
            }
            used.insert(integersIn: start...end)
            return start...end
        }
    }
}
