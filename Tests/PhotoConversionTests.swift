import AppKit
import PDFKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

@main
struct PhotoConversionTests {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let ctx = CGContext(data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: 0, green: 0.5, blue: 1, alpha: 0.8)
        ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        let input = root.appendingPathComponent("test.heic")
        let writer = CGImageDestinationCreateWithURL(input as CFURL, UTType.heic.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(writer, ctx.makeImage()!, [kCGImagePropertyOrientation: 6] as CFDictionary)
        precondition(CGImageDestinationFinalize(writer))
        let original = try Data(contentsOf: input)
        for (format, type) in [(PhotoFormat.jpeg, UTType.jpeg), (.png, .png), (.webP, .webP)] {
            let existing = root.appendingPathComponent("test.\(format.suffix)")
            let sentinel = Data("do not overwrite".utf8)
            try sentinel.write(to: existing)
            let result = try PhotoEncoder.convert(input, to: format, in: root)
            let unchanged = try Data(contentsOf: existing)
            precondition(unchanged == sentinel && existing != result)
            let source = CGImageSourceCreateWithURL(result as CFURL, nil)!
            let photo = CGImageSourceCreateImageAtIndex(source, 0, nil)!
            precondition(CGImageSourceGetType(source) as String? == type.identifier)
            precondition(photo.width == 48 && photo.height == 64)
            if format == .png {
                let converted = try PhotoEncoder.convert(result, to: .png, in: root)
                precondition(converted != result && fm.fileExists(atPath: result.path))
            }
        }
        let after = try Data(contentsOf: input)
        precondition(original == after)
        let invalid = root.appendingPathComponent("bad.heic")
        try Data("invalid".utf8).write(to: invalid)
        do {
            _ = try PhotoEncoder.convert(invalid, to: .jpeg, in: root)
            fatalError("Accepted corrupt photo")
        } catch PhotoEncoder.Failure.unsupported {}
        let before = try fm.contentsOfDirectory(atPath: root.path)
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try PhotoEncoder.convert(input, to: .png, in: root)
        }
        do {
            _ = try await cancelled.value
            fatalError("Ignored cancellation")
        } catch is CancellationError {}
        let final = try fm.contentsOfDirectory(atPath: root.path)
        precondition(Set(before) == Set(final))
        print("Photo orientation, JPEG/PNG/WebP decoding, original and collision safety, invalid input and cancellation passed")
        let half = try PhotoEncoder.convert(input, to: .webP, in: root, percent: 50, quality: 55)
        let limited = try PhotoEncoder.convert(input, to: .jpeg, in: root, maxEdge: 32, quality: 75)
        for output in [half, limited] {
            let resized = try PhotoEncoder.decode(output, maxEdge: 1920)
            precondition(resized.width == 24 && resized.height == 32)
        }

        let doc = root.appendingPathComponent("sample.rtf")
        let title = NSAttributedString(string: "한글 문서 Hello")
        let data = try title.data(from: NSRange(location: 0, length: title.length),
                                  documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        try data.write(to: doc)
        let text = root.appendingPathComponent("notes.txt")
        try String(repeating: "first page\n", count: 90).appending("last page").write(to: text, atomically: true, encoding: .utf8)
        let state = FileConversion(folder: root)
        state.load([input])
        precondition(state.target == .image(.jpeg))
        state.resize = .percent
        state.percent = "0"
        precondition(state.validation != nil)
        state.load([doc, input, text])
        precondition(state.target == .pdf && state.combining && state.validation == nil)
        state.move(1, by: -1)
        precondition(state.files == [input, doc, text])
        let ordered = state.files
        state.remove(1)
        precondition(state.files == [input, text])
        state.cancel()
        precondition(state.stage == .empty && state.files.isEmpty && state.results.isEmpty)
        state.load([doc, input, text])
        state.start()
        state.cancel()
        while state.stage == .running { await Task.yield() }
        precondition(state.results.isEmpty && state.message?.contains("취소") == true)
        state.reset()
        let pdf = try await Task.detached { try PDFExporter.export(ordered, in: root) }.value
        let combined = PDFDocument(url: pdf)!
        precondition(combined.pageCount >= 4)
        precondition(combined.page(at: 1)?.string?.contains("한글 문서") == true)
        precondition(combined.page(at: combined.pageCount - 1)?.string?.contains("last page") == true)
        state.load([pdf])
        precondition(state.selection.extracting && state.validation != nil)
        let excerpt = try PDFExporter.export([pdf], in: root, pages: "3, 1-2")
        let extracted = PDFDocument(url: excerpt)!
        precondition(extracted.pageCount == 3 && extracted.page(at: 0)?.string?.contains("first page") == true)
        precondition(extracted.page(at: 2)?.string?.contains("Hello") == true)
        let duplicate = try PDFExporter.export([pdf], in: root, pages: "1")
        precondition(duplicate != excerpt && PDFDocument(url: excerpt)?.pageCount == 3)
        let beforeFailure = try fm.contentsOfDirectory(atPath: root.path)
        for range in ["", "0", "1-0", "1,1", "1-2,2", "999"] {
            do {
                _ = try PDFExporter.export([pdf], in: root, pages: range)
                fatalError("Accepted an invalid page range")
            } catch ConversionError.range {}
        }
        do {
            _ = try PDFExporter.export([input, invalid], in: root)
            fatalError("Saved a partial PDF")
        } catch PhotoEncoder.Failure.unsupported {}
        let afterFailure = try fm.contentsOfDirectory(atPath: root.path)
        let unchangedDocument = try Data(contentsOf: doc)
        precondition(Set(beforeFailure) == Set(afterFailure) && unchangedDocument == data)
        state.load([input, half])
        precondition(state.target == .pdf && state.combining)
        let imagesPDF = try PDFExporter.export(state.files, in: root)
        precondition(PDFDocument(url: imagesPDF)?.pageCount == 2)
        let capped = try PhotoEncoder.convert(input, to: .jpeg, in: root, limitKB: 2)
        let cappedBytes = try Data(contentsOf: capped)
        precondition(cappedBytes.count <= 2000)
        let renamed = try FileTools.copy(text, in: root, prefix: "자료", number: 7)
        let saved = try Data(contentsOf: renamed)
        precondition(renamed.lastPathComponent == "자료_007.txt" && saved == (try? Data(contentsOf: text)))
        for prefix in ["자료", "../escape"] {
            do {
                _ = try FileTools.copy(text, in: root, prefix: prefix, number: 7)
                fatalError("Allowed overwrite or invalid name")
            } catch ConversionError.tool {}
        }
        let archive = try FileTools.archive([input, renamed], unpack: false, in: root)
        let unpacked = try FileTools.archive([archive], unpack: true, in: root)
        let roundTrip = try Data(contentsOf: unpacked.appendingPathComponent(renamed.lastPathComponent))
        precondition(roundTrip == saved)
        let malicious = root.appendingPathComponent("escape.zip")
        try Data(base64Encoded: "UEsDBBQAAAAAAKsVlV37OSuCAwAAAAMAAAAKAAAALi4vb3V0c2lkZWJhZFBLAQIUAxQAAAAAAKsVlV37OSuCAwAAAAMAAAAKAAAAAAAAAAAAAACAAQAAAAAuLi9vdXRzaWRlUEsFBgAAAAABAAEAOAAAACsAAAAAAA==")!.write(to: malicious)
        do {
            _ = try FileTools.archive([malicious], unpack: true, in: root)
            fatalError("Unsafe ZIP extracted")
        } catch ConversionError.tool {}
        precondition(!fm.fileExists(atPath: root.appendingPathComponent("escape").path))
        let ocrSource = try PDFExporter.export([doc], in: root)
        let recognized = try await Task.detached { try TextRecognition.extract(ocrSource, in: root) }.value
        let words = try String(contentsOf: recognized, encoding: .utf8)
        precondition(words.lowercased().contains("hello"))
        let book = URL(fileURLWithPath: "상품.XLSX")
        precondition(NativeDocument(book) == .excel)
        precondition(!NativeDocument.isLegacy(book))
        let legacy = root.appendingPathComponent("기존.xls")
        try Data().write(to: legacy)
        state.load([legacy])
        precondition(!state.allowLegacyOffice && state.validation != nil)
        do {
            _ = try PDFExporter.export([legacy], in: root)
            fatalError("Invoked Office without opt-in")
        } catch ConversionError.tool(let reason) { precondition(reason.contains("선택")) }

        let sub = root.appendingPathComponent("동명")
        try fm.createDirectory(at: sub, withIntermediateDirectories: false)
        let other = sub.appendingPathComponent(text.lastPathComponent)
        try fm.copyItem(at: text, to: other)
        state.reset()
        state.add([text, other, text])
        precondition(state.files == [text, other] && !state.combining)
        state.add([invalid])
        precondition(state.files == [text, other, invalid] && !state.combining)
        state.add((1...500).map { sub.appendingPathComponent("\($0).txt") })
        precondition(state.files.count == 3 && state.message != nil)
        state.start()
        while state.stage == .running { await Task.yield() }
        precondition(state.results.count == 2 && Set(state.results).count == 2)
        precondition(state.problems[invalid] != nil && state.saved[text] != state.saved[other])
        state.editUnfinished()
        precondition(state.stage == .ready && state.files == [invalid])
        state.remove(0)
        state.add([pdf, excerpt])
        precondition(state.combining)
        state.merge = false
        state.pages = "1"
        precondition(state.validation == nil && state.extracting)
        state.start()
        while state.stage == .running { await Task.yield() }
        precondition(state.results.count == 2 && state.results.allSatisfy { PDFDocument(url: $0)?.pageCount == 1 })
        state.add([text, doc])
        state.merge = true
        state.pdfName = "../invalid"
        precondition(state.validation != nil)
        state.pdfName = "월간 보고서.pdf"
        state.add([input])
        state.move(2, by: -1)
        state.remove(1)
        precondition(state.combining && state.pdfName == "월간 보고서.pdf")
        state.start()
        while state.stage == .running { await Task.yield() }
        precondition(state.results.first?.lastPathComponent == "월간 보고서.pdf")
        let link = PDFAnnotation(bounds: CGRect(x: 55, y: 45, width: 70, height: 20), forType: .link, withProperties: nil)
        link.url = URL(string: "https://example.com")
        extracted.page(at: 0)?.addAnnotation(link)
        extracted.page(at: 0)?.rotation = 90
        let withLink = root.appendingPathComponent("회전.pdf")
        precondition(extracted.write(to: withLink))
        let joined = try PDFExporter.export([withLink, input, pdf], in: root, outputName: "월간 보고서")
        precondition(joined.lastPathComponent == "월간 보고서 2.pdf")
        let joinedPDF = PDFDocument(url: joined)!
        precondition(joinedPDF.pageCount == 4 + combined.pageCount)
        precondition(joinedPDF.page(at: 0)?.rotation == 90)
        precondition(joinedPDF.page(at: 0)?.annotations.first?.url == link.url)
        state.load([text, invalid])
        state.start()
        while state.stage == .running { await Task.yield() }
        precondition(state.results.isEmpty && state.problems[invalid] != nil)
        state.editUnfinished()
        precondition(state.combining && state.files == [text, invalid])
        print("Incremental multi-select, PDF output names, partial retry, links, rotation and batch extraction passed")
        // Locally generated workbook. C2:C4 lack saved SUM results, C5 has
        // a deliberate cached 240. The line chart references C2:C5 without a cache.
        let workbook = URL(fileURLWithPath: "Tests/Fixtures/Monthly.xlsx")
        let workbookData = try Data(contentsOf: workbook)
        let report = try await Task.detached { try PDFExporter.export([workbook], in: root) }.value
        let reportText = PDFDocument(url: report)?.string ?? ""
        let fields = reportText.split(whereSeparator: \.isWhitespace)
        for value in ["195", "70", "119", "240"] {
            precondition(fields.filter { $0 == value }.count == 2, "Missing table or chart label: \(value)")
        }
        precondition(reportText.contains("생활비") && !fields.contains("237"))
        precondition((try? Data(contentsOf: workbook)) == workbookData)
        print("Embedded XLSX formula restoration, cache preservation and chart labels passed")
        let word = root.appendingPathComponent("한글과 표.docx")
        try title.data(from: NSRange(location: 0, length: title.length),
                       documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]).write(to: word)
        let exported = try await Task.detached { try PDFExporter.export([word], in: root, engine: .allowLegacyOffice) }.value
        precondition(PDFDocument(url: exported)?.string?.contains("Hello") == true)
        precondition(NativeDocument(URL(fileURLWithPath: "자료.ppt")) == .powerpoint)
        precondition(NativeDocument(URL(fileURLWithPath: "문서.hwpx")) == .hangul)
        print("Photo merge, target size, numbered copies, ZIP round trip, unsafe ZIP rejection and offline OCR passed")
        print("Resizing, format routing, Korean RTF, pagination, merge, extraction and collision safety passed")
    }
}
