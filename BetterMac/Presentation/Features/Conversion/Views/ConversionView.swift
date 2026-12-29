import SwiftUI

struct ConversionView: View {
    @ObservedObject var conversion: FileConversion
    @Environment(\.colorScheme) private var scheme
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            DashboardCard(title: conversion.stage == .empty ? "파일 추가" : "변환 작업", symbol: "doc.badge.arrow.up", minimumHeight: 0) {
                ConversionControls(conversion: conversion)
                    .padding(16)
                    .frame(maxWidth: .infinity, minHeight: 172)
                    .background(scheme.panelAction.opacity(targeted ? 0.13 : conversion.stage == .empty ? 0.035 : 0), in: RoundedRectangle(cornerRadius: 14))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14)
                            .strokeBorder(scheme.panelAction.opacity(targeted ? 1 : conversion.stage == .empty ? 0.4 : 0), style: StrokeStyle(dash: [5, 5]))
                            .allowsHitTesting(false)
                    }
                    .dropDestination(for: URL.self) { urls, _ in
                        guard conversion.stage != .running, !conversion.isPicking else { return false }
                        conversion.add(urls)
                        return true
                    } isTargeted: { targeted = $0 }
                Label("이 Mac에서 처리하고 원본과 별도로 저장합니다.", systemImage: "lock")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if conversion.stage == .empty {
                DashboardCard(title: "지원하는 파일", symbol: "square.stack.3d.up", minimumHeight: 0) {
                    supported("사진", "크기 · 목표 용량 · PDF 합치기", "HEIC, HEIF, JPEG, PNG, WebP, TIFF", .photo)
                    Divider()
                    supported("문서", "PDF로 저장", "HWP·HWPX, XLSX, PPTX, DOCX는 내장 엔진으로 변환합니다.\n구형 XLS, PPT, DOC는 해당 Microsoft 앱이 필요합니다.", .document)
                    Divider()
                    supported("텍스트", "PDF로 저장", "ODT, RTF, TXT, MD, CSV, TSV", .other)
                    Divider()
                    supported("PDF", "페이지 추출 · 합치기 · OCR", "사진과 PDF에서 한글과 영문을 TXT로 추출합니다.", .pdf)
                    Divider()
                    supported("파일", "ZIP 압축 · 풀기 · 이름 변경", "번호를 붙인 사본을 만들고 원본을 보존합니다.", .archive)
                }
            }
        }
    }

    private func supported(_ title: String, _ action: String, _ detail: String, _ type: FileKind) -> some View {
        HStack(spacing: 10) {
            Image(systemName: type.symbol).foregroundStyle(.secondary).frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(title).fontWeight(.medium)
                    Spacer()
                    Text(action).font(.callout)
                }
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

}

struct ConversionFileList: View {
    @ObservedObject var conversion: FileConversion

    var body: some View {
        Group {
            if conversion.files.count > 4 {
                ScrollView { rows }.frame(height: 160)
            } else { rows }
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
    }

    private var rows: some View {
        let duplicates = Dictionary(grouping: conversion.files, by: \.lastPathComponent).filter { $0.value.count > 1 }
        return LazyVStack(spacing: 2) {
            ForEach(Array(conversion.files.enumerated()), id: \.element) { index, file in
                HStack(spacing: 8) {
                    Text("\(index + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: 23, alignment: .trailing)
                    Image(systemName: FileKind.identify(file).symbol).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: file.lastPathComponent).fontWeight(.medium)
                            .lineLimit(2).truncationMode(.middle).help(file.path)
                        if let problem = conversion.problems[file] {
                            Text(problem).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                        } else if duplicates[file.lastPathComponent] != nil {
                            Text(verbatim: file.deletingLastPathComponent().lastPathComponent)
                                .font(.caption).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if conversion.stage == .ready {
                        if let name = conversion.previewName(index) {
                            Text("→ " + name).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary).help(name)
                        }
                        if conversion.combining || conversion.target == .rename {
                            move(file, index, -1, "위로")
                            move(file, index, 1, "아래로")
                        }
                        Button { conversion.remove(index) } label: {
                            Image(systemName: "xmark.circle").foregroundStyle(.secondary)
                                .frame(width: 26, height: 26).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .help("목록에서 빼기").accessibilityLabel("\(file.lastPathComponent) 목록에서 빼기")
                    } else if let url = conversion.saved[file] {
                        Button {
                            if conversion.target == .pdf { NSWorkspace.shared.open(url) }
                            else { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                        } label: {
                            HStack(spacing: 5) {
                                Text(verbatim: url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                                Image(systemName: "arrow.up.right")
                            }
                        }.buttonStyle(.link).help(url.path).accessibilityLabel("\(url.lastPathComponent) 보기")
                    }
                }.frame(minHeight: 34)
            }
        }
    }

    private func move(_ file: URL, _ index: Int, _ direction: Int, _ title: String) -> some View {
        Button { conversion.move(index, by: direction) } label: {
            Image(systemName: direction < 0 ? "chevron.up" : "chevron.down")
                .frame(width: 26, height: 26).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel("\(file.lastPathComponent) \(title)")
            .disabled(!conversion.files.indices.contains(index + direction))
    }
}

struct ConversionControls: View {
    @ObservedObject var conversion: FileConversion
    @Environment(\.colorScheme) private var scheme
    var compact = false
    var narrow = false

    var body: some View {
        VStack(spacing: compact ? 10 : 15) {
            switch conversion.stage {
            case .empty:
                Button { conversion.choose() } label: {
                    VStack(spacing: 9) {
                        Image(systemName: "square.and.arrow.down").font(.title).foregroundStyle(scheme.panelAction)
                        Text("사진, 문서, PDF 또는 파일을 여기에 놓으세요").font(.headline)
                        Text("파일 여러 개 선택").font(.callout.weight(.semibold))
                            .foregroundStyle(scheme.panelAction.ink).padding(.horizontal, 20)
                            .frame(height: 32).background(scheme.panelAction, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .frame(maxWidth: .infinity, minHeight: 96).contentShape(Rectangle())
                }.buttonStyle(.plain)
            case .ready:
                if compact {
                    quickSelection
                    if conversion.target == .rename || conversion.extracting {
                        destination
                    }
                } else {
                    HStack {
                        Text(conversion.summary).font(.headline)
                        Text(conversion.size).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        Button { conversion.choose() } label: { Label("파일 추가", systemImage: "plus") }
                    }
                    ConversionFileList(conversion: conversion)
                    HStack {
                        Text("작업").fontWeight(.medium)
                        Spacer()
                        taskPicker.fixedSize()
                    }
                    destination
                    ConversionOptions(conversion: conversion)
                }
                if let issue = conversion.validation, !(compact && conversion.extracting && conversion.pages.isEmpty) {
                    Text(issue).font(.caption).foregroundStyle(.secondary).lineLimit(compact ? 1 : nil).help(issue)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !compact {
                    HStack {
                        Button { conversion.choose(directory: true) } label: {
                            Label(conversion.folder == .downloadsDirectory ? "다운로드" : conversion.folder.lastPathComponent, systemImage: "folder")
                                .lineLimit(1).truncationMode(.middle)
                            Image(systemName: "chevron.up.chevron.down").font(.caption2)
                        }
                        .help(conversion.folder.path).buttonStyle(.plain)
                        Spacer()
                        Button("취소") { conversion.cancel() }
                            .help("파일 선택을 비웁니다. 원본은 그대로 유지됩니다.")
                        Button(conversion.command) { conversion.start() }
                            .buttonStyle(PanelActionStyle(kind: .primary)).disabled(conversion.validation != nil)
                    }.controlSize(.large)
                }
            case .running:
                HStack {
                    Text("\(conversion.command) 중").font(.headline)
                    Spacer()
                    Text("\(conversion.processed) / \(conversion.files.count)").monospacedDigit()
                }
                ProgressView(value: Double(conversion.processed), total: Double(max(conversion.files.count, 1)))
                HStack {
                    Text("\(conversion.current) → \(conversion.target.title)").foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button(conversion.cancelling ? "취소 중…" : "취소") { conversion.cancel() }
                        .disabled(conversion.cancelling).buttonStyle(PanelActionStyle(kind: .stop))
                }
            case .finished:
                let count = conversion.results.count
                HStack(spacing: 10) {
                    Image(systemName: conversion.message == nil ? "checkmark.circle.fill" : "exclamationmark.circle")
                        .foregroundStyle(conversion.message == nil ? Color.mint : .orange).font(.title)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(count > 0 ? "\(conversion.target.title) \(count)개 저장 완료" : "저장한 파일이 없습니다").font(.headline)
                        if count > 0 && conversion.target != .unzip {
                            Text(verbatim: count == 1 ? conversion.results[0].lastPathComponent : conversion.size)
                                .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                .help(conversion.folder.path)
                        }
                    }
                    Spacer()
                }
                if !compact { ConversionFileList(conversion: conversion) }
                HStack {
                    Button("새 변환") { conversion.reset() }.buttonStyle(PanelActionStyle())
                    Spacer()
                    if count > 0 {
                        if conversion.target == .pdf, count == 1, let pdf = conversion.results.first {
                            Button("PDF 열기") { NSWorkspace.shared.open(pdf) }
                        }
                        if conversion.target == .pdf {
                            Button { conversion.copyResults() } label: { Image(systemName: "doc.on.doc") }
                                .help("모두 복사").accessibilityLabel("모두 복사")
                        } else {
                            Button("모두 복사") { conversion.copyResults() }
                        }
                        Button("Finder에서 보기") { NSWorkspace.shared.activateFileViewerSelecting(conversion.results) }
                            .buttonStyle(PanelActionStyle(kind: .primary))
                    }
                }.controlSize(.large)
            }
            if !compact && conversion.stage == .finished && !conversion.problems.isEmpty {
                Button(conversion.combining ? "합칠 목록 수정" : "저장하지 못한 파일 다시 선택") { conversion.editUnfinished() }
                    .help("저장된 파일은 그대로 유지합니다.")
            }
            if let message = conversion.message {
                Text(message).font(.callout).foregroundStyle(.orange).lineLimit(compact ? 2 : nil).help(message)
            }
        }
        .disabled(conversion.isPicking || !conversion.enabled)
    }

    private var taskPicker: some View {
        Picker("작업", selection: $conversion.target) {
            if conversion.selection.onlyPhotos {
                if compact {
                    ForEach(PhotoFormat.allCases, id: \.self) { format in
                        Text("\(format.rawValue)로 변환").tag(ConversionTarget.image(format))
                    }
                } else {
                    Text("사진 변환 · 압축").tag(conversion.photoTarget)
                }
            }
            if conversion.selection.supportsPDF {
                Text(compact ? "PDF" : (conversion.selection.extracting ? "페이지 추출" : "PDF 저장 · 합치기")).tag(ConversionTarget.pdf)
            }
            if conversion.selection.supportsOCR { Text("문자 추출 (OCR)").tag(ConversionTarget.ocr) }
            if conversion.selection.kinds == [.archive] { Text("ZIP 압축 풀기").tag(ConversionTarget.unzip) }
            Text("ZIP 압축").tag(ConversionTarget.zip)
            Text("이름 일괄 변경").tag(ConversionTarget.rename)
        }.labelsHidden().controlSize(.large).accessibilityLabel("변환 작업")
    }

    private var quickSelection: some View {
        let layout = narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 9)) : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            HStack(spacing: 12) {
                scheme.panelAction
                    .frame(width: narrow ? 22 : 32, height: narrow ? 22 : 32)
                    .mask { Image(systemName: conversion.selection.onlyPhotos ? "photo" : "doc")
                        .font(.system(size: narrow ? 18 : 24)) }
                    .frame(width: narrow ? 34 : 54, height: narrow ? 34 : 54)
                    .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 4) {
                    if let first = conversion.files.first {
                        Text(verbatim: first.lastPathComponent).font(.headline).lineLimit(2)
                            .truncationMode(.middle).help(first.path)
                    }
                    Text([conversion.summary, conversion.size].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                taskPicker.frame(width: narrow ? 135 : 110)
                Button { conversion.cancel() } label: {
                    Label("취소", systemImage: "xmark")
                }.buttonStyle(PanelActionStyle()).fixedSize().help("원본을 유지하고 선택을 비웁니다.")
                Button(conversion.command) { conversion.start() }
                    .buttonStyle(PanelActionStyle(kind: .primary)).fixedSize()
                    .disabled(conversion.validation != nil)
            }
        }
    }

    @ViewBuilder private var destination: some View {
        if conversion.target == .rename {
            HStack {
                TextField("파일 이름", text: $conversion.prefix).textFieldStyle(.roundedBorder)
                    .accessibilityLabel("공통 이름")
                Text("시작 번호")
                TextField("1", text: $conversion.firstNumber).textFieldStyle(.roundedBorder)
                    .accessibilityLabel("시작 번호").frame(width: 72)
            }
        } else if case .image = conversion.target {
            Picker("저장 형식", selection: $conversion.target) {
                ForEach(PhotoFormat.allCases, id: \.self) { format in
                    Text(format.rawValue).tag(ConversionTarget.image(format))
                }
            }.pickerStyle(.segmented).labelsHidden().controlSize(.large)
        } else if conversion.target != .pdf {
            Label(conversion.target == .ocr ? "한글 · 영어 → TXT" : (conversion.target == .zip ? "ZIP 한 개로 저장" : "파일별 새 폴더에 풀기"),
                  systemImage: conversion.target == .ocr ? "text.viewfinder" : "doc.zipper")
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if conversion.extracting {
            HStack {
                Text(conversion.files.count > 1 ? "파일별 추출 범위" : "추출할 페이지")
                TextField("예: 1-3, 5", text: $conversion.pages).textFieldStyle(.roundedBorder)
                    .accessibilityLabel("추출할 페이지")
            }
        }
    }
}
