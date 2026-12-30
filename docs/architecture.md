# BetterMac 구조와 디버깅

## 먼저 확인할 것

저장소 루트에서 다음 명령을 실행합니다. 관리자 권한이나 헬퍼 설치가 필요하지 않습니다.

```bash
bash scripts/diagnose.sh
swift test --package-path Modules --scratch-path "$PWD/.build/modules"
```

[진단 스크립트](../scripts/diagnose.sh)는 응용 프로그램 폴더의 버전과 소스 ID, 저장된 충전 상한, macOS의 전원 상태, 두 헬퍼의 실행 위치와 PID를 읽습니다. `app`, `battery`, `fans`, `helpers` 중 하나를 인수로 주면 그 부분만 출력합니다. 진단은 XPC 요청을 보내거나 하드웨어를 변경하지 않습니다. 팬 RPM과 연결 응답은 앱의 터빈에서 확인하세요.

| 관찰한 현상 | 다음 확인 |
| --- | --- |
| 설치 소스와 작업 소스가 다름 | 설정의 소스 ID와 `bash scripts/build-info.sh` 첫 줄을 비교합니다. Git 커밋이 달라도 빌드 입력은 같을 수 있습니다. |
| 저장 상한 두 개가 다름 | 볼트가 켜져 있는지, 헬퍼가 승인됐는지, 교정 중인지 확인합니다. |
| 두 상한이 같지만 계속 충전됨 | 전류와 전원 연결을 확인하고 볼트의 관측 메시지를 봅니다. macOS 잔량 보정 여부도 확인합니다. 정책 파일만으로 제어 성공을 판단할 수 없습니다. |
| 헬퍼가 실행 중이지만 연결 미확인 | 설정 → 앱 관리에서 승인 상태를 보고 XPC 응답과 서명을 확인합니다. 구형 팬 헬퍼를 강제 종료하지 마세요. |
| 팬에 RPM만 표시됨 | 팬별 `controllable` 값과 센서 응답을 확인합니다. 읽기 전용 기종은 제어를 숨깁니다. |

## 의존성 방향

[Swift 패키지](../Modules/Package.swift)가 두 모듈의 경계를 정의합니다. 앱은 둘을 사용하고 위젯은 도메인만 사용합니다. 두 모듈에는 SwiftUI, IOKit, ServiceManagement, XPC 연결이 없습니다.

```text
BetterMac/Presentation       화면과 입력, 관측 상태
           ↓
BetterMacApplication         실행 순서와 출력 포트 → BetterMacDomain  정책과 값
           ↑
BetterMac/Adapters           포트 구현 → PowerUI, XPC, launchd
BetterMac/Composition        화면, 실행 로직, 구현체를 조립
```

[AppServices](../BetterMac/Composition/AppServices.swift)가 실제 구현을 연결합니다. [출력 포트](../Modules/Sources/BetterMacApplication/Ports)에는 제어에 필요한 동작을 정의합니다. 앱 전용 [연결 인터페이스](../BetterMac/Ports/HelperConnections.swift)는 상태 조회, 연결 초기화, 승인 화면을 담당합니다. [AppModel](../BetterMac/Presentation/State/AppModel.swift)은 화면이 공유하는 상태와 초기화를 보관합니다. 기능별 이벤트 처리는 같은 폴더의 확장에 있습니다.

| 기능 | 시작점 | 정책과 실행 | macOS 접점 |
| --- | --- | --- | --- |
| 충전 상한 | [ChargeControl](../BetterMac/Presentation/Features/Volt/State/ChargeControl.swift) | [ChargePolicy](../Modules/Sources/BetterMacDomain/Battery/ChargePolicy.swift) → [ApplyChargePolicy](../Modules/Sources/BetterMacApplication/Battery/ApplyChargePolicy.swift) | [BatteryHelperClient](../BetterMac/Adapters/Battery/BatteryHelperClient.swift) → [배터리 데몬](../BetterMacBatteryHelper/BatteryPolicy.swift) |
| 실제 충전 확인 | [BatteryMonitoring](../BetterMac/Presentation/Features/Volt/State/BatteryMonitoring.swift) | [BatteryLimitObservation](../Modules/Sources/BetterMacDomain/Battery/BatteryLimitObservation.swift) | [MacBattery](../BetterMac/Adapters/Battery/MacBattery.swift) |
| 팬 | [FanControl](../BetterMac/Presentation/Features/Turbine/State/FanControl.swift) | [FanCommand](../Modules/Sources/BetterMacDomain/Fans/FanCommand.swift) → [ControlFans](../Modules/Sources/BetterMacApplication/Fans/ControlFans.swift) | [FanHelperClient](../BetterMac/Adapters/Fans/FanHelperClient.swift) → [팬 데몬](../BetterMacFanHelper/FanHelperService.swift) |
| 헬퍼 설치·해제 | [HelperManagement](../BetterMac/Presentation/State/Helpers/HelperManagement.swift) | [HelperPlan](../Modules/Sources/BetterMacDomain/Helpers/HelperPlan.swift) → [ManageHelpers](../Modules/Sources/BetterMacApplication/Helpers/ManageHelpers.swift) | [MacHelperRegistry](../BetterMac/Adapters/Helpers/MacHelperRegistry.swift) |
| 빠른 제어 표시·순서 | [미리보기](../BetterMac/Presentation/Appearance/AppearanceView.swift) | [QuickAccess](../BetterMac/Presentation/Notch/QuickAccess.swift) | [노치](../BetterMac/Presentation/Notch/NotchView.swift) |

디스플레이, 네트워크, 잠자기는 [기능별 상태](../BetterMac/Presentation/Features)에서, 로그인은 [앱 설정](../BetterMac/Presentation/State/AppPreferences.swift)에서 [각 macOS 구현](../BetterMac/Adapters)을 직접 호출합니다. 별도 실행 모듈은 충전·팬·헬퍼 관리에 적용했습니다. [Rust](../Core/lib.rs)는 실시간 전송 속도와 온도별 팬 목표치를 계산합니다. 실제 제어와 인증은 기존 Swift·Objective-C 경로에서 수행합니다.

## 사이드바 기능

[Feature](../BetterMac/Presentation/Features/Feature.swift)는 순서·이름·아이콘과 표시 규칙을 정의합니다. [FeatureDestination](../BetterMac/Presentation/Features/FeatureDestination.swift)은 화면을, [FeatureControl](../BetterMac/Presentation/Features/FeatureControl.swift)은 설정과 각 화면의 공통 스위치를 연결합니다. 각 폴더의 `Views`는 화면, `State`는 동작을 담당합니다. 저장 프로퍼티는 [AppModel](../BetterMac/Presentation/State/AppModel.swift)에서 공유합니다.

| 기능 | 폴더 | 저장 ID | 끌 때 처리 |
| --- | --- | --- | --- |
| 졸피뎀 | [Zolpidem](../BetterMac/Presentation/Features/Zolpidem) | `caffeine` | 타이머 종료, 잠자기 방지 해제 |
| 볼트 | [Volt](../BetterMac/Presentation/Features/Volt) | `battery` | 기본 충전 정책 복구 후 잔량·온도 수집 중지 |
| 터빈 | [Turbine](../BetterMac/Presentation/Features/Turbine) | `turbine` | 팬 자동 제어 복구 후 센서 조회 중지 |
| 프리즘 | [Prism](../BetterMac/Presentation/Features/Prism) | `display` | 미리보기 취소, 소프트웨어 디밍 해제, 화면 검색 중지 |
| 네트워크 | [Network](../BetterMac/Presentation/Features/Network) | `network` | 전송량 조회와 속도 측정 취소, Wi-Fi 상태 유지 |
| 파일 변환 | [Conversion](../BetterMac/Presentation/Features/Conversion) | `conversion` | 진행 중인 변환 취소, 이미 저장한 파일 유지 |
| 번역 | [Translation](../BetterMac/Presentation/Features/Translation) | `translation` | 요청 무효화, 원문과 결과 비우기 |

일반 설정 → 기능 관리에는 일곱 기능을 모두 표시하고 미지원 기종은 구분합니다. 끈 기능은 `DisabledFeatures`에 기록하며 개요·사이드바·노치에서 제외합니다. 해당 화면을 열고 있었다면 설정으로 이동합니다. 개요, 모양과 노치, 일반 설정은 항상 접근할 수 있습니다. 빠른 제어 순서, 충전 상한과 팬 설정은 별도로 보존합니다. 볼트와 터빈은 복구 실패 시 켜진 상태를 유지합니다. 헬퍼 등록과 업데이트 관리는 앱에서 공통으로 수행하며, 졸피뎀의 덮개 잠자기 방지는 볼트와 독립적으로 배터리 헬퍼를 사용합니다.

[첫 실행 안내](../BetterMac/Presentation/Settings/SetupGuide.swift)는 [기존 설정](../BetterMac/Adapters/Preferences/SetupPreferences.swift)을 먼저 확인합니다. 신규 사용자의 경우 설정 완료 시점에 선택을 저장하고 서비스와 헬퍼 등록을 시작합니다. [노치](../BetterMac/Presentation/Notch)는 화면 상단의 작은 패널에서 포인터와 파일 놓기를 처리합니다. 빠른 제어는 활성화된 기능에서 사용자가 숨긴 항목을 제외합니다. 표시 순서와 숨김 상태는 `NotchOrder`와 `NotchHidden`에 저장하고 과거의 `MenuBarItems`와 `MenuBarCardWidths`는 수정하지 않습니다. 미리보기와 실제 노치는 [NotchTile](../BetterMac/Presentation/Notch/NotchTile.swift)을 공유합니다. [세부 제어](../BetterMac/Presentation/Notch/Controls/NotchDisclosure.swift)는 포인터가 머물거나 사용자가 버튼을 누르면 펼쳐집니다. 노치를 끄면 Dock에 앱을 표시하고 노치를 다시 켜면 기존 Dock 설정을 복원합니다.

## 노치 열기와 접기

[NotchDwell](../BetterMac/Presentation/Notch/NotchMotion.swift)은 1단에 2초간 머물면 포커스를 바꾸지 않고 2단을 엽니다. 클릭은 즉시 열고 이탈·클릭·파일 드래그는 대기를 취소합니다. 1단은 숨김 상태를 존중하며 충전 관리 또는 충전 중인 배터리, 양수 RPM, VPN 연결 수와 잠자기 방지 상태를 아이콘으로 표시합니다. 2단은 터빈 뒤로 VPN을 한 번만 이동합니다. 이후 편집 결과는 그대로 유지합니다.

노치 접기는 [NotchController](../BetterMac/Presentation/Notch/NotchController.swift)의 `animateFold`에서 세부 설정, 조작부, 전체 패널로 구분합니다. [NotchReveal](../BetterMac/Presentation/Notch/NotchReveal.swift)은 상단 중앙을 고정하고 열 때 가로와 세로 순으로, 닫을 때 역순으로 마스크를 변경합니다. 창 크기가 갑자기 바뀌면 `finishFold`에 중단점을 두고, 다시 열기 전의 완료 콜백이 무시되는지 확인합니다. 동작 줄이기를 켜면 애니메이션 없이 상태를 전환합니다.

## 텍스트 번역

macOS 15부터 [번역 화면](../BetterMac/Presentation/Features/Translation/Views/TranslationView.swift)과 노치가 [TextTranslation](../BetterMac/Presentation/Features/Translation/State/TextTranslation.swift) 하나를 공유합니다. 서비스 메뉴는 [Info.plist](../BetterMac/Info.plist)의 `NSServices`와 [AppDelegate.translateSelection](../BetterMac/Composition/BetterMacApp.swift)에서 연결합니다. 원문과 결과는 메모리에만 보관합니다.

번역이 멈추면 `phase`에 기록된 요청 ID와 실행 위치(`sidebar`, `notch`)부터 확인하세요. 언어를 바꾸거나 입력하면 지원과 설치 상태만 조회합니다. 사용자가 언어팩 받기를 선택할 때만 준비를 요청하고, 설치 직후에는 번역 버튼을 누를 때까지 기다립니다. 해당 화면 하나만 [MacTranslation](../BetterMac/Adapters/Translation/MacTranslation.swift)의 SwiftUI 번역 작업을 생성합니다. 원문이나 언어를 바꾸거나 요청을 시작한 화면을 닫으면 해당 요청을 무효화합니다. 다른 화면의 닫힘과 이전 요청의 응답은 현재 결과에 영향을 주지 않습니다. `Tests/TranslationTests.swift`는 언어 다운로드 없이 이 경로를 검사합니다.

## 파일 변환

노치와 사이드바는 [FileConversion](../BetterMac/Presentation/Features/Conversion/State/FileConversion.swift)을 공유합니다. [FileSelection](../BetterMac/Adapters/Conversion/ConversionFiles.swift)이 입력 조합을 분류하고 [PhotoEncoder](../BetterMac/Adapters/Conversion/PhotoEncoder.swift)와 [PDFExporter](../BetterMac/Adapters/Conversion/PDFExporter.swift)가 백그라운드에서 저장합니다. 텍스트·RTF·ODT는 [DocumentRenderer](../BetterMac/Adapters/Conversion/DocumentRenderer.swift)가 그립니다. 사진과 PDF의 OCR은 Vision을 사용합니다.

[NativeDocument](../BetterMac/Adapters/Conversion/NativeDocument.swift)는 XLSX·PPTX·DOCX와 HWP·HWPX를 내장 엔진으로 보냅니다. 구형 XLS·PPT·DOC에서 사용자가 명시적으로 허용할 때만 Microsoft 앱을 조회하고 임시 사본을 엽니다.

선택과 드롭은 준비 중인 목록에 입력 순서대로 추가합니다. 같은 경로만 중복 제거하며 파일별 저장은 실패한 파일과 성공한 결과를 구분합니다. PDF 병합과 추출은 PDFKit의 페이지를 재사용합니다. 이미지와 텍스트만 모은 작업은 한 페이지씩 그립니다.

[Core/Files](../Core/Files)는 office2pdf, IronCalc, rhwp, ZIP을 묶은 일반 사용자 권한의 단기 프로세스입니다. XPC 서비스나 시작 항목으로 등록하지 않습니다. [빌드 스크립트](../scripts/build-files.sh)가 Cargo.lock 기준으로 빌드하고 앱에 넣습니다. [FileTools](../BetterMac/Adapters/Conversion/FileTools.swift)가 임시 위치에서 완료된 결과만 게시합니다. 내장 엔진은 취소 시 종료하며 외부 Office 앱은 임시 사본을 닫을 때까지 기다립니다.

준비 중 취소하면 선택을 비웁니다. 실행 중 취소하면 작성 중인 임시 PDF를 정리하고 이미 저장한 파일은 유지합니다. Debug 빌드 후 `bash scripts/verify-conversion.sh`로 회전, 크기, 문서 페이지, 혼합 병합, 취소와 덮어쓰기 방지를 확인합니다.

[prepare-office.py](../scripts/prepare-office.py)는 Cargo 캐시에서 고정 버전의 office2pdf를 빌드 폴더에 복사한 뒤 꺾은선 값 표시 패치를 적용합니다. XLSX에서 직접 참조하는 셀 범위에 차트 캐시가 없으면 로컬 셀에서 보완합니다. 수식에 저장된 결과가 있으면 그대로 사용하고, 결과가 비어 있는 숫자 수식은 IronCalc로 계산을 시도합니다. 외부 참조, 미지원 수식, 8MB가 넘는 시트 XML의 누락된 결과는 복원을 보장하지 않습니다. 수정된 XML은 임시 메모리에서만 사용합니다.

## Xcode에서 한 기능만 확인하기

1. 실제 장치 없이 확인하려면 Xcode로 `Modules/Package.swift`를 엽니다. [UseCaseTests](../Modules/Tests/BetterMacTests/UseCaseTests.swift)의 테스트 이름 옆 실행 버튼을 누릅니다. 테스트용 포트가 호출 순서와 값을 기록합니다.
2. 충전은 `ApplyChargePolicy.execute`의 `policy.upper`, `nativeLimit`, `Outcome`을 봅니다. 예를 들어 65%를 허용하면 `upper == 65`, `nativeLimit == nil`입니다. `submitted`는 요청 전달을 의미합니다. 실제 결과는 `BatteryLimitObservation.observe`에서 별도로 확인합니다.
3. 팬은 `ControlFans.apply`에서 인덱스와 RPM을, 설치는 `ManageHelpers.execute`에서 대상과 사전 검증 결과를 확인합니다. 승인 대기, 실행 중, XPC 응답, 하드웨어 반영은 각각 구분합니다.
4. 앱 전체는 `BetterMac.xcodeproj`의 BetterMac 스킴으로 빌드합니다. 배포 앱과 디버그 앱을 동시에 실행하면 같은 환경설정과 헬퍼에 접근할 수 있습니다. 정책만 수정할 때는 패키지 테스트를 먼저 사용하세요.

앱 화면은 [Features](../BetterMac/Presentation/Features), [Notch](../BetterMac/Presentation/Notch), [Settings](../BetterMac/Presentation/Settings)에 있습니다. 앱 파일이나 타깃을 추가하면 `project.yml`과 `xcodegen generate` 결과를 함께 반영합니다. 패키지 내부 파일은 SwiftPM이 자동으로 찾습니다. 전체 검증은 `bash scripts/verify.sh`입니다.

[배터리 제어 기록](battery-control.md) · [헬퍼 교체와 복구](helper-build-isolation.md) · [팬 안전 점검](fan-lifecycle.md)

## 네트워크 및 VPN

[네트워크 화면](../BetterMac/Presentation/Features/Network/Views/NetworkView.swift)은 유선·Wi-Fi 상태와 속도 측정, VPN 프로필을 함께 보여 줍니다. 속도 측정은 macOS의 현재 경로를 따르므로 분할 터널에서는 측정 대상이 VPN을 거치지 않을 수 있습니다. 네트워크 기능을 끄면 해당 화면과 주기적인 상태 조회가 사라집니다. 기존 연결을 자동으로 해제하지 않습니다.

- [VPNKit](../VPN/App/Workspace.swift)은 네트워크 화면과 [노치의 VPN 목록](../VPN/App/QuickControls.swift)이 상태 모델을 공유합니다. 네트워크 화면을 열 때마다 WireGuard 확장 승인을 확인합니다. ‘나중에’를 선택하면 다음에 화면을 열 때까지 자동 안내를 보류합니다. 노치의 펼침과 상태 조회만으로 연결하거나 확장을 등록하지 않습니다. [모델](../VPN/App/Model.swift)에서 프로필 저장, 연결 요청, OS가 보고한 상태를 따로 확인하세요.
- 앱과 노치의 VPN 목록은 [프로필 목록](../VPN/App/ProfileCatalog.swift)의 `quickProfiles`를 공유합니다. 즐겨찾기가 먼저 나오고 각 그룹 안에서는 이름순을 유지합니다. [프로필 탭](../VPN/App/Dashboard.swift)의 검색과 ‘연결됨’ 필터는 해당 탭에만 적용합니다. 별표를 눌러도 화면과 연결 상태는 그대로 유지합니다.
- 1단과 2단을 오갈 때 같은 상태 조회 작업을 유지하며 노치를 닫으면 중단합니다. VPN 카드는 프로필 목록만 열고 닫습니다. 포커스는 다른 카드와 같은 기본 버튼에 맡깁니다. 버튼 바깥에 `focusable()`을 추가하면 노치를 열 때 VPN에만 포커스 테두리가 생길 수 있습니다. 카드 하단에 260ms 머물거나 아래 방향키를 누르면 목록이 열립니다. 스페이스와 Return은 클릭처럼 목록을 열고 닫습니다. 최근 연결 식별자는 목록의 ‘최근 사용’ 표시에 씁니다. 연결 요청은 프로필별 조작부에서만 전달합니다. 다른 WireGuard 프로필이 사용 중이면 차단하고, 사용 중인 경로와 겹치면 상세 화면에서 확인하도록 합니다. 연결된 프로필만 집계하며 대역 경고도 활성 경로끼리 비교합니다. 속도 측정은 별도로 아래에서 펼칩니다.
- [WireGuard 어댑터](../VPN/App/VPN.swift)는 BetterMac 터널 ID만 대상으로 삼습니다. [키체인](../VPN/App/Vault.swift)에 저장한 설정은 연결 시 메모리로 전달합니다. 배포 서명에서 메인 앱의 전용 키체인 그룹을 지정하고 프로비저닝 프로파일의 허용 범위를 검사합니다. [시스템 확장](../VPN/Tunnel/PacketTunnelProvider.swift)은 앱 번들에 포함되며 Rust [구성 분석](../VPN/crates/core)과 [BoringTun 연동](../VPN/crates/runtime)을 사용합니다.
- L2TP/IPsec은 [macOS 네트워크 서비스](../VPN/App/MacL2TP.swift)가 제어합니다. [프로필 삭제 서비스](../VPN/ProfileAgent)는 현재 사용자와 양쪽 서명을 확인합니다. BetterMac에서 만든 연결 해제 상태의 프로필만 재검사 후 삭제합니다. Tailscale은 [서명 확인을 거친 로컬 앱](../VPN/App/Mesh.swift)에 요청합니다.
- 검증에는 `bash scripts/verify-vpn.sh --screenshots`를 사용합니다. 테스트 프로필과 메모리 내 패킷만 사용합니다. 실제 확장 승인, 원격 서버 연결, 기기 관리의 프로필 설치와 삭제는 별도 검증 대상입니다.
- [배포 전 검사](../scripts/prepare-vpn-signing.py)는 앱과 터널의 Developer ID 프로파일 및 인증서 일치 여부를 확인합니다. 두 파일 모두 저장소 밖 또는 무시되는 `.build/signing/`에 보관합니다. 개발자 계정에 연결해 새 인증서를 만들지 않습니다.
