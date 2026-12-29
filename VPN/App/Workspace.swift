import SwiftUI

/// Shared by the network tab and the shortcut in the notch. No polling until presented.
@MainActor public struct VPNView: View {
  static let shared = Model(
    store: KeychainStore(), vpn: MacVPN(), mesh: TailscaleCLI(), l2tp: MacL2TP(),
    installer: MacProfileInstaller(), favoriteStore: LocalFavorites(), recentDefaults: .standard)

  private let windowRequest: Int
  public init(windowRequest: Int = 0) { self.windowRequest = windowRequest }
  public var body: some View { Workspace(m: Self.shared, windowRequest: windowRequest) }
}

struct Workspace: View {
  @ObservedObject var m: Model
  var windowRequest = 0
  @Environment(\.scenePhase) private var phase
  @AppStorage("vpn.hideOffline") private var hideOffline = false
  @State private var targeted = false

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      navigation
      if let error = m.vaultError {
        HStack {
          Label(error, systemImage: "lock.trianglebadge.exclamationmark")
          Spacer()
          Button("재시도") { m.reload() }
        }.padding(14).panel(14)
      }
      if m.systemStartHint != nil {
        HStack {
          Text("WireGuard는 여기에서 프로필을 선택한 뒤 연결하세요.").foregroundStyle(.secondary)
          Spacer()
          Button("확인") { m.systemStartHint = nil }
        }
      }
      detail.id(m.screen)
    }
    .overlay {
      if targeted {
        RoundedRectangle(cornerRadius: 16).strokeBorder(
          Color.vpn, style: StrokeStyle(lineWidth: 2, dash: [8, 5]))
          .allowsHitTesting(false)
      }
    }
    .font(.ui(size: 14)).tint(.vpn)
    #if !VPN_TEST
    // A new tab presentation or explicit reopen is a new visit. Refocusing the
    // app after “later”, polling and returning from System Settings are not.
    .task(id: windowRequest) {
      // Checking approval must not wait for a separate VPN service to respond.
      async let approval: Void = m.checkExtension(onOpen: true)
      await m.start()
      await approval
    }
    .task {
      var tick = 0
      while !Task.isCancelled {
        do { try await Task.sleep(for: .seconds(1)) } catch { return }
        guard NSApp.isActive else { continue }
        m.sample()
        tick += 1
        if tick.isMultiple(of: 8), [.home, .ranges, .profile(.tailscale)].contains(m.screen) {
          await m.refreshMesh()
        }
      }
    }
    #endif
    .dropDestination(for: URL.self) { urls, _ in
      guard !m.showingSetup, m.iconPicker == nil, m.addition == nil,
        urls.count == 1, let url = urls.first, url.isFileURL,
        url.pathExtension.lowercased() == "conf" else { return false }
      m.prepare(url)
      return true
    } isTargeted: {
      targeted = $0
    }
    .sheet(item: $m.iconPicker) { id in ProfileIconPicker(m: m, id: id) }
    .sheet(isPresented: $m.showingSetup) {
      ExtensionSetup(m: m)
    }
    .sheet(
      isPresented: Binding(
        get: { m.addition != nil }, set: { if !$0 && !m.submitting { m.addition = nil } })
    ) {
      AddProfileSheet(m: m)
    }
    .alert(
      "VPN", isPresented: Binding(get: { m.error != nil }, set: { if !$0 { m.error = nil } })
    ) {
      Button("확인") { m.error = nil }
    } message: {
      Text(m.error ?? "")
    }
    #if !VPN_TEST
    .onChange(of: phase) { _, v in
      if v == .active {
        m.refreshWorkspace()
        if m.showingSetup || m.screen == .settings { Task { await m.checkExtension() } }
      }
    }
    .task(id: l2tpInterval) {
      if m.screen.isL2TP || m.screen == .home || m.screen == .ranges { await m.refreshL2TP() }
      while !Task.isCancelled {
        do { try await Task.sleep(for: l2tpInterval) } catch { return }
        if m.l2tpRequest != nil || NSApp.isActive { await m.refreshL2TP() }
      }
    }
    .onChange(of: m.screen) { _, v in
      if v == .settings { Task { await m.checkExtension() } }
      if [.home, .ranges, .profile(.tailscale)].contains(v) { Task { await m.refreshMesh() } }
    }
    #endif
  }
  private var navigation: some View {
    HStack(spacing: 6) {
      ViewThatFits(in: .horizontal) {
        tabs(icons: true).fixedSize()
        tabs(icons: false).fixedSize()
        ScrollView(.horizontal, showsIndicators: false) { tabs(icons: false) }
      }
      Spacer(minLength: 0)
      Glyph("arrow.clockwise", "새로 고침") { m.refreshWorkspace() }.disabled(m.refreshing)
    }
    .background(alignment: .bottom) { Rectangle().fill(.primary.opacity(0.12)).frame(height: 1) }
  }

  private func tabs(icons: Bool) -> some View {
    HStack(spacing: icons ? 14 : 2) {
      tab(.home, "프로필", "shield", icons)
      tab(.ranges, "대역 비교", "arrow.left.arrow.right", icons)
      tab(.usage, "사용량", "chart.bar", icons)
      tab(.history, "연결 기록", "clock", icons)
      tab(.settings, "VPN 설정", "slider.horizontal.3", icons)
    }
  }

  private func tab(_ screen: Screen, _ name: String, _ symbol: String, _ icons: Bool) -> some View {
    let back = screen == .home && m.screen.isProfile
    let selected = m.screen == screen || back
    return Button { m.screen = screen } label: {
      HStack(spacing: 7) {
        if back || icons { Image(systemName: back ? "chevron.left" : symbol).accessibilityHidden(true) }
        Text(name).font(.system(size: icons ? 14 : 13, weight: selected ? .semibold : .medium))
      }
      .foregroundStyle(selected ? Color.primary : Color.secondary)
      .padding(.horizontal, icons ? 10 : 7).frame(height: 42)
      .overlay(alignment: .bottom) {
        if selected { Capsule().fill(Color.vpn).frame(height: 3) }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(back ? "프로필 목록으로 돌아가기" : name)
    .accessibilityLabel(back ? "프로필 목록으로 돌아가기" : name)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private var l2tpInterval: Duration {
    if m.l2tpRequest != nil { return .seconds(1) }
    return .seconds(m.screen.isL2TP || m.screen == .home || m.screen == .ranges ? 3 : 20)
  }
  private var title: String {
    switch m.screen {
    case .home: return "홈"
    case .ranges: return "대역 비교"
    case .usage: return "사용량"
    case .settings: return "설정"
    case .history: return "연결 기록"
    case .profile(let id): return m.catalog.first { $0.id == id }?.name ?? id.kind
    }
  }
  @ViewBuilder private var detail: some View {
    switch m.screen {
    case .home: Dashboard(m: m)
    case .ranges: RangeScreen(m: m)
    case .profile(.l2tp(let id)): L2TPScreen(m: m, id: id)
    case .profile(.tailscale): MeshScreen(m: m)
    case .profile(.wireGuard): if let p = m.selected { ProfileScreen(m: m, p: p) }
    case .usage: UsageScreen(m: m)
    case .history:
      VStack(alignment: .leading, spacing: 27) {
        HStack {
          Text(title).font(.pageTitle)
          Spacer()
          Button("기록 지우기") { m.entries = [] }.disabled(m.entries.isEmpty)
        }
        History(entries: m.entries)
      }
    case .settings:
      VStack(alignment: .leading, spacing: 24) {
        Text(title).font(.pageTitle)
        VStack(alignment: .leading, spacing: 20) {
          LabeledContent("온라인 Tailscale 기기만 보기") {
            Toggle("온라인 기기만 보기", isOn: $hideOffline).labelsHidden().toggleStyle(.switch)
          }
          Divider()
          HStack {
            Label("WireGuard 네트워크 확장", systemImage: "shield")
            Spacer()
            Text(m.extensionState.label).foregroundStyle(.secondary)
            Button("초기 설정…") { m.showingSetup = true }
          }
        }.padding(25).panel()
        Label("WireGuard 프로필은 이 Mac의 키체인에 저장해요. 연결 기록은 앱을 종료하면 지워져요.", systemImage: "lock")
          .foregroundStyle(
            .secondary)
      }
    }
  }
}


// Keep the network tools with the profile list, without losing access to a running test.
@MainActor public struct VPNHomeAccessory<Content: View>: View {
  @ObservedObject private var m = VPNView.shared
  private let alwaysVisible: Bool
  private let content: Content

  public init(alwaysVisible: Bool, @ViewBuilder content: () -> Content) {
    self.alwaysVisible = alwaysVisible
    self.content = content()
  }

  public var body: some View {
    if m.screen == .home || alwaysVisible { content }
  }
}
