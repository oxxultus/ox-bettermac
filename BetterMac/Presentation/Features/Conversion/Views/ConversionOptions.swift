import SwiftUI

struct ConversionOptions: View {
    @ObservedObject var conversion: FileConversion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch conversion.target {
            case .ocr:
                note("이 Mac에서 파일별로 글자를 인식합니다. 흐린 글자나 표의 읽기 순서는 결과를 확인하세요.")
            case .rename:
                if let name = conversion.previewName(0) { note("첫 사본 · " + name) }
                note("원본을 유지합니다. 같은 이름의 파일은 덮어쓰지 않습니다.")
            case .zip: note("일반 파일을 최대 2GB까지 압축합니다. 폴더는 선택할 수 없습니다.")
            case .unzip: note("ZIP당 최대 2GB · 10,000개 항목. 암호화된 파일과 심볼릭 링크는 지원하지 않습니다.")
            case .image(let format):
                HStack {
                    Text("크기")
                    Spacer()
                    Picker("크기 조절", selection: $conversion.resize) {
                        ForEach(FileConversion.Resize.allCases, id: \.self) { Text($0.rawValue) }
                    }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 194)
                    if conversion.resize != .original {
                        let edge = conversion.resize == .edge
                        TextField(edge ? "긴 변" : "비율", text: edge ? $conversion.longEdge : $conversion.percent)
                            .multilineTextAlignment(.trailing).textFieldStyle(.roundedBorder).frame(width: 62)
                        Text(edge ? "px" : "%").foregroundStyle(.secondary)
                    }
                }
                if let dimensions = conversion.dimensions {
                    note(dimensions).monospacedDigit()
                }
                if format != .png {
                    Divider()
                    HStack {
                        Text("압축")
                        Spacer(minLength: 0)
                        Picker("압축 방식", selection: $conversion.useLimit) {
                            Text("품질").tag(false)
                            Text("목표 용량").tag(true)
                        }.labelsHidden().pickerStyle(.segmented).frame(width: 145)
                        if conversion.capped {
                            TextField("500", text: $conversion.limitKB)
                                .multilineTextAlignment(.trailing).textFieldStyle(.roundedBorder)
                                .frame(width: 78).accessibilityLabel("사진당 최대 KB")
                            Text("KB 이하").foregroundStyle(.secondary)
                        } else {
                            Slider(value: $conversion.quality, in: 10...100, step: 1)
                                .accessibilityLabel("압축 품질").frame(maxWidth: 190)
                            Text("\(Int(conversion.quality))%").monospacedDigit().frame(width: 42, alignment: .trailing)
                        }
                    }
                }
                let hint = format == .png ? "PNG는 무손실로 저장합니다." : "품질을 낮추면 보통 용량이 줄어듭니다."
                note(conversion.capped ? "사진마다 목표 용량에 맞게 품질을 조정하고 필요하면 해상도를 낮춥니다." : "원본 비율을 유지하고 확대하지 않습니다. " + hint)
            case .pdf:
                let input = conversion.selection
                if input.usesPaper {
                    HStack {
                        Text("용지")
                        Spacer()
                        Self.paperPicker($conversion.paper)
                    }
                }
                if input.files.count > 1 {
                    HStack {
                        Text("저장 방식")
                        Spacer()
                        Picker("저장 방식", selection: $conversion.merge) {
                            Text(input.kinds == [.pdf] ? "파일별 추출" : "파일별 PDF").tag(false)
                            Text("하나로 합치기").tag(true)
                        }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 260)
                    }
                }
                if conversion.canNamePDF {
                    HStack {
                        Text("파일 이름")
                        TextField(conversion.defaultPDFName, text: $conversion.pdfName)
                            .textFieldStyle(.roundedBorder).accessibilityLabel("저장할 PDF 이름")
                        Text(".pdf").foregroundStyle(.secondary)
                    }
                } else if !conversion.extracting {
                    note(input.kinds.contains(.pdf) ? "원래 이름으로 각각 저장합니다. 기존 PDF는 그대로 복사합니다." : "원래 이름으로 각각 저장하고 이름이 겹치면 번호를 붙입니다.")
                }
                if input.kinds.contains(.pdf) && (conversion.combining || conversion.extracting) {
                    note("페이지 크기와 회전은 유지됩니다. 양식과 전자 서명은 원본을 확인하세요.")
                }
                if input.usesEmbedded {
                    note("내장 엔진으로 변환합니다. 글꼴과 쪽 나눔, 차트, 저장되지 않은 수식 결과가 달라질 수 있습니다.")
                }
                if !input.legacyApps.isEmpty {
                    Toggle("구형 XLS·PPT·DOC에만 Microsoft 앱 사용", isOn: $conversion.allowLegacyOffice)
                        .toggleStyle(.checkbox)
                    if conversion.allowLegacyOffice {
                        note("해당 앱에서 임시 사본을 엽니다. 자동화와 파일 접근 권한이 필요할 수 있습니다.")
                    } else if !conversion.combining && input.files.contains(where: { !NativeDocument.isLegacy($0) }) {
                        note("선택하지 않으면 구형 문서는 건너뛰고 나머지 파일을 변환합니다.")
                    }
                }
                if input.files.contains(where: { FileKind.documentExtensions.contains($0.pathExtension.lowercased()) }) {
                    note("ODT·RTF는 기본 서식을 사용하며 MD·CSV·TSV는 텍스트로 저장합니다.")
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    static func paperPicker(_ paper: Binding<PaperSize>) -> some View {
        Picker("용지 크기", selection: paper) {
            ForEach(PaperSize.allCases, id: \.self) { Text($0.rawValue) }
        }.pickerStyle(.segmented).labelsHidden().frame(width: 145)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
