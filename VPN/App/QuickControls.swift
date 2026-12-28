import SwiftUI

enum QuickVPNAction: String {
  case connect = "연결", disconnect = "해제", cancel = "취소"
  case setup = "설정", review = "경로 확인", blocked = "다른 연결 사용 중"
}

extension Model {
  var quickProfiles: [ProfileSummary] {
    catalog.filter { item in
      if item.id == .tailscale, case .failure(_, true) = mesh { return false }
      return item.id != .tailscale || !isReadingMesh
    }
  }

  var quickTarget: ProfileSummary? {
    let items = quickProfiles
    if let recentID { return items.first(where: { $0.id == recentID }) }
    // A first visit can see an already-connected service. Never pick an arbitrary
    // disconnected profile by name, position or the order async reads completed.
    let online = items.filter(\.online)
    return online.count == 1 ? online.first : nil
  }

  private func overlapsActiveRoute(_ id: ProfileID) -> Bool {
    guard let routes = report.input[id], !activeReport.input.isEmpty else { return false }
    var candidate = activeReport.input
    candidate[id] = routes
    return RouteReport(candidate).count > activeReport.count
  }

  func quickAction(for id: ProfileID) -> QuickVPNAction? {
    switch id {
    case .wireGuard(let uuid):
      guard profiles.contains(where: { $0.id == uuid }) else { return nil }
      if activeID == uuid {
        switch link {
        case .online: return .disconnect
        case .starting, .retrying: return .cancel
        case .permission: return .setup
        default: return nil
        }
      }
      guard link == .idle else { return .blocked }
      guard vaultError == nil, vpnReady, extensionState == .enabled else { return .setup }
    case .l2tp(let key):
      guard let item = l2tp.items.first(where: { $0.id == key }), canRequestL2TP(item) else { return nil }
      if item.action == .disconnect { return .disconnect }
      if item.action == .cancel { return .cancel }
    case .tailscale:
      guard !meshBusy, !refreshing, let state = mesh.value?.state else { return nil }
      if state == .running { return .disconnect }
      guard state == .stopped else { return .setup }
    }
    return overlapsActiveRoute(id) ? .review : .connect
  }

  // Recheck the exact action after the button event. A stale Disconnect must
  // never turn into Connect, even when the selected profile changes externally.
  func performQuick(_ action: QuickVPNAction, for id: ProfileID) async {
    guard [.connect, .disconnect, .cancel].contains(action), quickAction(for: id) == action else { return }
    switch id {
    case .wireGuard(let uuid):
      if action == .connect {
        guard let profile = profiles.first(where: { $0.id == uuid }) else { return }
        await connect(profile)
      } else { disconnect() }
    case .l2tp(let key):
      guard let item = l2tp.items.first(where: { $0.id == key }) else { return }
      await changeL2TP(item)
    case .tailscale:
      await setMesh(action == .connect)
    }
  }

  // Counts are independent of the default target, the search filter and interface state.
  var activeCount: Int { quickProfiles.filter(\.online).count }

  var activeWarnings: [String] {
    guard !activeReport.matches.isEmpty else { return [] }
    let names = Dictionary(uniqueKeysWithValues: quickProfiles.map { ($0.id, $0.name) })
    return activeReport.matches.prefix(3).map {
      let a = names[$0.outer.owner] ?? $0.outer.owner.kind
      let b = names[$0.inner.owner] ?? $0.inner.owner.kind
      return "\(a) · \(b)    \($0.inner.block.label)"
    }
  }

  var quickFailure: String? { error ?? vaultError ?? l2tpFailure?.message }

  func routeQuick(_ action: QuickVPNAction, item: ProfileSummary, openApp: () -> Void) {
    guard quickAction(for: item.id) == action else { return }
    switch action {
    case .setup, .review:
      select(item.id)
      openApp()
    case .blocked: break
    default: Task { await self.performQuick(action, for: item.id) }
    }
  }
}

extension VPNView {
  /// The notch keeps one observer from glance to tools, including when the list is folded.
  public static func monitorNotch() async {
    #if !VPN_TEST
    let model = shared
    async let approval: Void = model.checkExtension()
    await model.start()
    await approval
    var tick = 0
    while !Task.isCancelled {
      await model.refreshL2TP()
      do { try await Task.sleep(for: .seconds(model.l2tpRequest == nil ? 3 : 1)) }
      catch { return }
      tick += 1
      if tick.isMultiple(of: 3) || model.mesh.value?.state == .starting { await model.refreshMesh() }
    }
    #endif
  }
}

@MainActor public struct VPNStatus<Content: View>: View {
  @ObservedObject private var m = VPNView.shared
  let content: (Int, Int) -> Content

  public init(@ViewBuilder content: @escaping (Int, Int) -> Content) { self.content = content }

  public var body: some View { content(m.activeCount, m.activeReport.count) }
}

@MainActor public struct VPNQuickTile: View {
  @ObservedObject private var m = VPNView.shared
  @Environment(\.colorScheme) private var scheme
  @State private var hoverTask: Task<Void, Never>?
  private let selected: Bool
  private let showList: () -> Void
  private let closeList: () -> Void
  private let openApp: () -> Void

  public init(selected: Bool, showList: @escaping () -> Void, closeList: @escaping () -> Void = {},
              openApp: @escaping () -> Void) {
    self.selected = selected
    self.showList = showList
    self.closeList = closeList
    self.openApp = openApp
  }

  public var body: some View {
    let target = m.quickTarget
    let count = m.activeCount
    let intent = target.flatMap { m.quickAction(for: $0.id) }
    let color = count > 0 ? Color.online : .secondary
    let name = target?.name ?? (m.isReadingProfiles ? "확인 중…" : "프로필 선택")
    let caption = subtitle(target, intent)
    let hint: String = switch intent {
    case nil, .blocked: "프로필 펼치기"
    case .some(let action): name + " " + action.rawValue
    }
    Button {
      guard let target, let intent, intent != .blocked else { showList(); return }
      m.routeQuick(intent, item: target, openApp: openApp)
    } label: {
      face(count: count, name: name, caption: target == nil ? "" : caption, online: target?.online == true)
    }
    .buttonStyle(.plain)
    .help(hint + " · 아래쪽에 머무르면 VPN 프로필과 설정이 열립니다.")
    .accessibilityLabel("VPN \(count)개 연결, \(name), \(caption)").accessibilityHint(hint)
    .accessibilityAction(named: selected ? "VPN 프로필 접기" : "VPN 프로필과 설정 펼치기") {
      if selected { closeList() } else { showList() }
    }
    .onKeyPress(.downArrow) { showList(); return .handled }
    .overlay(alignment: .bottom) {
      // This strip is independent of the connection button, including during a delayed hover.
      Image(systemName: selected ? "chevron.compact.up" : "chevron.compact.down")
        .font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
        .frame(maxWidth: .infinity).frame(height: 22).contentShape(Rectangle())
        .onHover { inside in
          hoverTask?.cancel()
          guard inside, !selected else { return }
          hoverTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
            showList()
          }
        }
        .onTapGesture {
          hoverTask?.cancel()
          if selected { closeList() } else { showList() }
        }
        .accessibilityHidden(true)
        .offset(y: 5)
    }
    .onDisappear { hoverTask?.cancel() }
    .onChange(of: m.quickFailure) { _, failure in
      if !selected && failure != nil { showList() }
    }
  }

  private func face(count: Int, name: String, caption: String, online: Bool) -> some View {
    let live = count > 0
    let color = live ? Color.online : .secondary
    let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
    let border = selected ? Color.accentColor : (live ? Color.online.opacity(0.4) : Color.primary.opacity(0.1))
    return VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .top, spacing: 4) {
        Image(systemName: live ? "checkmark.shield.fill" : "shield")
          .font(.system(size: 16, weight: .medium)).foregroundStyle(color)
          .frame(width: 31, height: 31)
          .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
        Spacer(minLength: 0)
        if live {
          Text("\(count)").font(.system(size: 12, weight: .bold)).monospacedDigit()
            .foregroundStyle(scheme == .dark ? Color.black : .white)
            .padding(.horizontal, 6).frame(height: 18).background(color, in: Capsule())
        } else { Circle().strokeBorder(color).frame(width: 7, height: 7).padding(.top, 2) }
      }
      Spacer(minLength: 5)
      Text("VPN").font(.system(size: 13, weight: .semibold))
      HStack(spacing: 3) {
        Text(name).truncationMode(.middle)
        if !caption.isEmpty { Text("· " + caption).fixedSize() }
      }
      .lineLimit(1).font(.system(size: 11, weight: .medium))
      .foregroundStyle(online ? Color.online : .secondary).padding(.top, 5)
    }
    .padding(12)
    .frame(maxWidth: .infinity).frame(height: 106)
    .background(Color.online.opacity(live ? 0.13 : 0), in: shape)
    .background(scheme == .light ? Color.white : Color.white.opacity(0.075), in: shape)
    .overlay { shape.strokeBorder(border) }
    .contentShape(shape)
  }

  private func subtitle(_ target: ProfileSummary?, _ action: QuickVPNAction?) -> String {
    if target?.online == true { return "켬" }
    guard let target else { return m.activeCount == 0 ? "연결 안 됨" : "\(m.activeCount)개 연결" }
    switch action {
    case .connect: return "끔"
    case .blocked: return "대기"
    case .setup: return "설정 필요"
    case .review: return "대역 확인"
    default: return target.status
    }
  }
}

struct ActiveRoutes: View {
  @ObservedObject var m: Model
  let openApp: () -> Void
  var body: some View {
    if m.activeReport.count > 0 {
      Button {
        m.screen = .ranges
        openApp()
      } label: {
        HStack(spacing: 10) {
          Image(systemName: "exclamationmark.triangle")
          VStack(alignment: .leading, spacing: 3) {
            Text("대역 겹침 \(m.activeReport.count)건").fontWeight(.semibold)
            ForEach(Array(m.activeWarnings.enumerated()), id: \.offset) { _, warning in
              Text(warning).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
            }
          }
          Spacer(minLength: 0)
          Label("대역 비교", systemImage: "chevron.right").labelStyle(.titleAndIcon).fixedSize()
        }
        .font(.callout).foregroundStyle(Color.overlap).padding(10)
        .background(Color.overlap.opacity(0.11), in: RoundedRectangle(cornerRadius: 10))
      }.buttonStyle(.plain)
    }
  }
}

struct ProfileSwitch: View {
  @ObservedObject var m: Model
  let item: ProfileSummary
  let openApp: () -> Void

  var body: some View {
    let action = m.quickAction(for: item.id)
    HStack(spacing: 9) {
      if action == .review || action == .setup || action == .cancel {
        if let action {
          Button(action.rawValue) { m.routeQuick(action, item: item, openApp: openApp) }
            .controlSize(.small).accessibilityLabel(item.name + " " + action.rawValue)
        }
      } else {
        Text(action == .blocked ? "다른 터널 사용 중" : item.status)
          .font(.callout).foregroundStyle(item.online ? Color.online : .secondary).lineLimit(1)
        Toggle(item.name, isOn: Binding(get: { item.online }, set: { next in
          guard let action, next != item.online, action == (next ? .connect : .disconnect) else { return }
          m.routeQuick(action, item: item, openApp: openApp)
        }))
        .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(.online)
        .disabled(action != .connect && action != .disconnect)
        .accessibilityLabel(item.name + " VPN").help(item.name + " · " + (action?.rawValue ?? item.status))
      }
    }
  }
}

@MainActor public struct VPNQuickControls: View {
  @ObservedObject private var m = VPNView.shared
  private let openApp: () -> Void
  public init(openApp: @escaping () -> Void) { self.openApp = openApp }

  public var body: some View {
    let items = m.quickProfiles
    VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 9) {
        Text("VPN 프로필").font(.headline)
        Text("\(m.activeCount)개 연결").foregroundStyle(m.activeCount > 0 ? Color.online : .secondary)
        Spacer()
        Button {
          m.screen = .home
          m.beginAddition()
          openApp()
        } label: { Label("프로필 추가", systemImage: "plus") }
        .controlSize(.small)
        Button { m.screen = .settings; openApp() } label: { Label("설정", systemImage: "slider.horizontal.3") }
          .controlSize(.small).accessibilityLabel("VPN 설정").help("VPN 설정 열기")
      }
      ActiveRoutes(m: m, openApp: openApp)
      if let error = m.quickFailure {
        HStack {
          Text(error).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          Spacer()
          Button("확인") { m.dismissQuickError() }.controlSize(.small)
        }
      }
      if items.isEmpty {
        Text(m.isReadingProfiles ? "VPN 상태 확인 중…" : "프로필 추가에서 첫 VPN을 등록하세요.")
          .foregroundStyle(.secondary)
      }
      ForEach(items) { item in
        Divider()
        HStack(spacing: 10) {
          Button { m.select(item.id); openApp() } label: {
            HStack(spacing: 10) {
              CustomProfileMark(m: m, id: item.id)
                .foregroundStyle(item.online ? Color.online : .secondary).frame(width: 24)
              VStack(alignment: .leading, spacing: 2) {
                Text(item.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(item.id.kind + (item.id == m.recentID ? " · 최근 연결" : ""))
                  .font(.caption).foregroundStyle(.secondary)
              }
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }.buttonStyle(.plain).help(item.name + " 세부 설정")
          ProfileSwitch(m: m, item: item, openApp: openApp)
        }.frame(minHeight: 36)
      }
    }
  }
}
