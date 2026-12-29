import AppKit
import SwiftUI

enum ConversionTarget: Hashable {
    case image(PhotoFormat), pdf, ocr, rename, zip, unzip

    var title: String {
        switch self {
        case .image(let format): format.rawValue
        case .pdf: "PDF"
        case .ocr: "TXT"
        case .rename: "사본"
        case .zip: "ZIP"
        case .unzip: "폴더"
        }
    }
}

@MainActor
final class FileConversion: ObservableObject {
    enum Stage { case empty, ready, running, finished }
    enum Resize: String, CaseIterable { case original = "원본", edge = "긴 변", percent = "비율" }

    @Published private(set) var stage: Stage = .empty
    @Published private(set) var selection = FileSelection()
    @Published private(set) var results: [URL] = []
    @Published private(set) var message: String?
    @Published private(set) var current = ""
    @Published private(set) var processed = 0
    @Published private(set) var folder = URL.downloadsDirectory
    @Published private(set) var isPicking = false
    @Published private(set) var enabled = true
    @Published private(set) var cancelling = false
    @Published private(set) var pageCount: Int?
    @Published private var pixels: (width: Int, height: Int)?
    @Published private var inputBytes: Int64?
    @Published private var outputBytes: Int64?
    @Published var target = ConversionTarget.image(.jpeg)
    @Published var resize = Resize.original
    @Published var longEdge = "1920"
    @Published var percent = "50"
    @Published var quality = 90.0
    @Published var useLimit = false
    @Published var limitKB = "500"
    @Published var prefix = "파일"
    @Published var firstNumber = "1"
    @Published var allowLegacyOffice = false
    @Published var pdfName = ""
    @Published private(set) var problems: [URL: String] = [:]
    @Published private(set) var saved: [URL: URL] = [:]
    @Published var paper = PaperSize.a4
    @Published var merge = false
    @Published var pages = ""

    private var discardAfterCancel = false
    private var operation: Task<Void, Never>?
    private var batch = UUID()

    init(folder: URL = .downloadsDirectory) { self.folder = folder }

    var files: [URL] { selection.files }
    var combining: Bool { target == .pdf && files.count > 1 && merge }
    var extracting: Bool { target == .pdf && selection.kinds == [.pdf] && !combining }
    var canNamePDF: Bool { target == .pdf && (files.count == 1 || combining) }
    var defaultPDFName: String {
        let first = files.first?.deletingPathExtension().lastPathComponent ?? ""
        return first + (combining ? " 외 \(files.count - 1)개" : (extracting ? " 추출" : ""))
    }
    var photoTarget: ConversionTarget {
        if case .image = target { return target }
        return .image(.jpeg)
    }
    var capped: Bool { useLimit && (target == .image(.jpeg) || target == .image(.webP)) }
    var command: String {
        switch target {
        case .pdf: return extracting ? "페이지 추출" : (combining ? "PDF로 합치기" : "PDF로 저장")
        case .image: return "사진 변환"
        case .ocr: return "문자 추출"
        case .rename: return "사본 저장"
        case .zip: return "ZIP 압축"
        case .unzip: return "압축 풀기"
        }
    }

    func previewName(_ index: Int) -> String? {
        guard files.indices.contains(index), target == .rename, let start = Int(firstNumber), (0...999999).contains(start) else { return nil }
        return try? FileTools.numberedName(files[index], prefix: prefix, number: start + index)
    }

    var summary: String {
        if selection.extracting { return pageCount.map { "PDF · \($0)쪽" } ?? "PDF" }
        let name = selection.kinds.count == 1 ? selection.kinds.first?.rawValue : nil
        return "\(name ?? "파일") \(files.count)개"
    }

    var size: String {
        func label(_ value: Int64) -> String { ByteCountFormatter.string(fromByteCount: value, countStyle: .file) }
        guard let outputBytes else { return inputBytes.map(label) ?? "" }
        guard let inputBytes, inputBytes > 0, message == nil else { return label(outputBytes) }
        let saving = Int(((1 - Double(outputBytes) / Double(inputBytes)) * 100).rounded())
        return "\(label(inputBytes)) → \(label(outputBytes))" + (saving > 0 ? " · \(saving)% 감소" : "")
    }

    var dimensions: String? {
        guard let pixels else { return nil }
        let original = "\(pixels.width) × \(pixels.height)"
        guard resize != .original, validation == nil else { return "원본 \(original) px" }
        let longest = max(pixels.width, pixels.height)
        let edge = resize == .edge ? Int(longEdge) ?? longest : longest * (Int(percent) ?? 100) / 100
        let scale = min(1, Double(max(1, edge)) / Double(longest))
        let w = max(1, Int((Double(pixels.width) * scale).rounded()))
        let h = max(1, Int((Double(pixels.height) * scale).rounded()))
        return "\(original) → 약 \(w) × \(h) px"
    }

    var validation: String? {
        if target == .rename {
            guard files.indices.allSatisfy({ previewName($0) != nil }) else { return "이름과 번호(0~999999)를 확인하세요." }
        } else if target == .zip {
            let names = files.map { $0.lastPathComponent.precomposedStringWithCanonicalMapping.lowercased() }
            if Set(names).count < files.count { return "ZIP에 넣을 파일 이름이 겹칩니다." }
            if (inputBytes ?? 0) > 2_000_000_000 { return "한 번에 최대 2GB까지 압축할 수 있습니다." }
        } else if target == .pdf {
            if canNamePDF {
                do { _ = try PDFExporter.baseName(pdfName) } catch { return error.localizedDescription }
            }
            if !allowLegacyOffice && !selection.legacyApps.isEmpty && (combining || files.allSatisfy(NativeDocument.isLegacy)) {
                return "구형 문서를 최신 형식으로 저장하거나 Microsoft 앱 사용을 선택하세요."
            }
            if extracting {
                if files.count == 1 && pageCount == nil { return "페이지 확인 중" }
                if pageCount == 0 { return ConversionError.pdf.localizedDescription }
                if pages.isEmpty { return "추출할 페이지를 입력하세요. 예: 1-3, 5" }
                if (try? PDFExporter.pageRanges(pages, count: pageCount ?? 1_000_000)) == nil {
                    return ConversionError.range.localizedDescription
                }
            }
        } else if case .image = target {
            if capped && !(1...100000).contains(Int(limitKB) ?? 0) { return "목표 용량은 1~100,000KB로 입력하세요." }
            if resize == .edge && !(1...16383).contains(Int(longEdge) ?? 0) { return "긴 변은 1~16,383px로 입력하세요." }
            if resize == .percent && !(1...100).contains(Int(percent) ?? 0) { return "비율은 1~100%로 입력하세요." }
        }
        return nil
    }

    func choose(directory: Bool = false) {
        guard enabled, !isPicking, stage != .running else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directory
        panel.canChooseFiles = !directory
        panel.allowsMultipleSelection = !directory
        panel.prompt = directory ? "여기에 저장" : "파일 선택"
        isPicking = true
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            guard let self else { return }
            defer { self.isPicking = false }
            guard self.enabled, response == .OK else { return }
            if directory {
                if let url = panel.urls.first { self.folder = url }
            } else { self.add(panel.urls) }
        }
    }

    func add(_ urls: [URL]) {
        guard enabled, stage != .running, !urls.isEmpty else { return }
        let existing = stage == .ready ? files : []
        var seen = Set(existing.map(\.standardizedFileURL))
        let additions = urls.filter { seen.insert($0.standardizedFileURL).inserted }
        guard !additions.isEmpty else { message = "이미 목록에 있는 파일입니다."; return }
        update(existing + additions, preserve: !existing.isEmpty)
        if additions.contains(where: NativeDocument.isLegacy) { allowLegacyOffice = false }
    }

    func load(_ urls: [URL]) {
        update(urls, preserve: false)
    }

    private func update(_ urls: [URL], preserve: Bool) {
        guard enabled, stage != .running else { return }
        let input: FileSelection
        do { input = try FileSelection(urls) }
        catch { message = error.localizedDescription; return }
        let previous = target, previousCount = files.count, combined = merge
        if !preserve { reset() }
        else {
            batch = UUID()
            pixels = nil
            inputBytes = nil
            pageCount = nil
            message = nil
        }
        selection = input
        if input.kinds == [.archive] { target = .unzip }
        else if !input.supportsPDF { target = .zip }
        else if input.onlyPhotos && files.count == 1 {
            switch files.first?.pathExtension.lowercased() {
            case "png": target = .image(.png)
            case "webp": target = .image(.webP)
            default: target = .image(.jpeg)
            }
        } else { target = .pdf }
        merge = input.onlyPhotos || input.kinds.contains(.pdf) || input.kinds.count > 1
        if preserve {
            switch previous {
            case .rename, .zip: target = previous
            case .ocr where input.supportsOCR: target = previous
            case .image where input.onlyPhotos && previousCount > 1: target = previous
            case .pdf where input.supportsPDF:
                target = previous
                if previousCount > 1 { merge = combined }
            default: break
            }
        }
        stage = .ready
        readInfo(urls, extracting: selection.extracting)
    }

    func move(_ index: Int, by offset: Int) {
        guard stage == .ready, files.indices.contains(index), files.indices.contains(index + offset) else { return }
        selection.files.swapAt(index, index + offset)
    }

    func remove(_ index: Int) {
        guard stage == .ready, files.indices.contains(index) else { return }
        var remaining = files
        remaining.remove(at: index)
        guard !remaining.isEmpty else { cancel(); return }
        update(remaining, preserve: true)
    }

    private func readInfo(_ urls: [URL], extracting: Bool = false, output: Bool = false) {
        let token = batch
        let preview = !output && selection.onlyPhotos && urls.count == 1
        Task {
            let info = await Task.detached(priority: .utility) {
                let size = urls.reduce(Int64(0)) { total, url in
                    total + Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                }
                var pixels: (width: Int, height: Int)?
                if preview, let first = urls.first, let image = try? PhotoEncoder.inspect(first) {
                    pixels = (image.width, image.height)
                }
                guard extracting, let first = urls.first,
                      (try? first.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                      let pdf = CGPDFDocument(first as CFURL),
                      pdf.isUnlocked, pdf.allowsCopying, pdf.allowsPrinting else { return (size, 0, pixels) }
                return (size, pdf.numberOfPages, pixels)
            }.value
            guard token == batch else { return }
            if output { outputBytes = info.0 } else { inputBytes = info.0 }
            if extracting { pageCount = info.1 }
            if preview { pixels = info.2 }
        }
    }

    func start() {
        guard enabled, stage == .ready, !files.isEmpty, !isPicking, validation == nil else { return }
        stage = .running
        message = nil
        let backend: OfficeEngine = allowLegacyOffice ? .allowLegacyOffice : .embedded
        let outputName = canNamePDF ? pdfName : ""
        let groups = combining || target == .zip ? [files] : files.map { [$0] }
        let directory = folder, output = target, sheet = paper, token = batch
        let ranges = extracting ? pages : nil
        let edge = resize == .edge ? Int(longEdge) : nil
        let scale = resize == .percent ? Int(percent) ?? 100 : 100
        let compression = Int(quality), limit = capped ? Int(limitKB) : nil
        let stem = prefix, startNumber = Int(firstNumber) ?? 1
        operation = Task { [self] in
            var failures = 0
            var reason: String?
            for (offset, group) in groups.enumerated() {
                guard !Task.isCancelled, let first = group.first else { break }
                current = first.lastPathComponent
                let worker = Task.detached(priority: .userInitiated) { [self] in
                    var source = first
                    do {
                        return try autoreleasepool {
                            switch output {
                            case .image(let format):
                                return try PhotoEncoder.convert(first, to: format, in: directory, maxEdge: edge,
                                                                percent: scale, quality: compression, limitKB: limit)
                            case .ocr: return try TextRecognition.extract(first, in: directory)
                            case .rename: return try FileTools.copy(first, in: directory, prefix: stem, number: startNumber + offset)
                            case .zip, .unzip: return try FileTools.archive(group, unpack: output == .unzip, in: directory)
                            case .pdf:
                                return try PDFExporter.export(group, in: directory, paper: sheet, pages: ranges,
                                                              engine: backend, outputName: outputName) { index in
                                    source = group[index]
                                    guard group.count > 1 else { return }
                                    Task { @MainActor [weak self] in
                                        guard let self, self.batch == token, self.stage == .running else { return }
                                        self.current = group[index].lastPathComponent
                                        self.processed = index
                                    }
                                }
                            }
                        }
                    } catch is CancellationError { throw CancellationError() }
                    catch { throw JobError(source: source, reason: error.localizedDescription) }
                }
                let result = await withTaskCancellationHandler { await worker.result } onCancel: { worker.cancel() }
                switch result {
                case .success(let url):
                    results.append(url)
                    if group.count == 1 { saved[first] = url }
                case .failure(let error):
                    if let failure = error as? JobError {
                        problems[failure.source] = failure.reason
                        failures += 1
                        if reason == nil { reason = "\(failure.source.lastPathComponent) · \(failure.reason)" }
                    }
                }
                processed = group.count > 1 ? group.count : processed + 1
            }
            operation = nil
            cancelling = false
            if discardAfterCancel { discardAfterCancel = false; reset(); return }
            if Task.isCancelled { message = "변환을 취소했습니다. 이미 저장된 파일은 유지됩니다." }
            else if let reason { message = "\(failures)건 실패 · \(reason)" }
            stage = .finished
            if !results.isEmpty && output != .unzip { readInfo(results, output: true) }
        }
    }

    private struct JobError: Error {
        let source: URL
        let reason: String
    }

    func editUnfinished() {
        guard stage == .finished, !isPicking, enabled, !problems.isEmpty else { return }
        let pending = files.filter { saved[$0] == nil }
        let previous = target, combined = combining, name = pdfName, range = pages, limited = useLimit
        load(pending)
        target = previous
        merge = combined
        pdfName = name
        pages = range
        useLimit = limited
    }

    func cancel() {
        if let operation {
            cancelling = true
            operation.cancel()
        } else {
            reset()
        }
    }

    func reset() {
        guard operation == nil else { return }
        batch = UUID()
        selection = FileSelection()
        results = []
        pixels = nil
        inputBytes = nil
        outputBytes = nil
        pageCount = nil
        pages = ""
        useLimit = false
        allowLegacyOffice = false
        pdfName = ""
        problems = [:]
        saved = [:]
        message = nil
        current = ""
        processed = 0
        stage = .empty
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        if !value { discardAfterCancel = operation != nil; cancel(); reset() }
    }

    func copyResults() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(results as [NSURL])
    }
}
