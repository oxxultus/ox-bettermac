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
    if let recentID, let item = items.first(where: { $0.id == recentID }) { return item }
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
}

/// The compact button owns refreshes only while this network card is visible.
/// The expanded list uses the same model and never starts a second polling loop.
@MainActor public struct VPNQuickControls: View {
  @ObservedObject private var m: Model
  private let expanded: Bool
  private let showList: () -> Void
  private let openApp: () -> Void

  public init(expanded: Bool, showList: @escaping () -> Void, openApp: @escaping () -> Void) {
    self.init(model: VPNView.shared, expanded: expanded, showList: showList, openApp: openApp)
  }

  init(model: Model, expanded: Bool, showList: @escaping () -> Void, openApp: @escaping () -> Void) {
    self.m = model
    self.expanded = expanded
    self.showList = showList
    self.openApp = openApp
  }

  public var body: some View {
    if expanded {
      list
    } else {
      summary
        .task {
          #if !VPN_TEST
          await m.start()
          guard !Task.isCancelled else { return }
          await m.checkExtension()
          var tick = 0
          while !Task.isCancelled {
            await m.refreshL2TP()
            do { try await Task.sleep(for: .seconds(m.l2tpRequest == nil ? 3 : 1)) }
            catch { return }
            tick += 1
            if tick.isMultiple(of: 3) || m.mesh.value?.state == .starting { await m.refreshMesh() }
          }
          #endif
        }
    }
  }

  private var summary: some View {
    HStack(spacing: 6) {
      if m.error != nil || m.l2tpFailure != nil || m.vaultError != nil {
        Button("VPN 오류 확인", action: showList)
      } else if let item = m.quickTarget {
        Image(systemName: item.online ? "lock.shield.fill" : "clock.arrow.circlepath")
          .foregroundStyle(item.online ? Color.green : .secondary)
        Text(item.name).lineLimit(1).truncationMode(.middle)
          .help(item.name + " · " + item.status)
        control(item)
      } else {
        Button(action: showList) { Label("VPN 목록", systemImage: "lock.shield") }
      }
    }.font(.callout).controlSize(.small)
  }

  private var list: some View {
    let items = m.quickProfiles
    return VStack(alignment: .leading, spacing: 9) {
      HStack {
        Label("VPN", systemImage: "lock.shield").font(.headline)
        Spacer()
        Button("앱에서 열기", action: openApp).controlSize(.small)
      }
      if let error = m.error ?? m.vaultError ?? m.l2tpFailure?.message {
        HStack {
          Text(error).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          Spacer()
          Button("확인") { m.dismissQuickError() }.controlSize(.small)
        }
      }
      if items.isEmpty {
        Text(m.isReadingProfiles ? "VPN 상태 확인 중…" : "앱에서 VPN 프로필을 추가하세요.")
          .foregroundStyle(.secondary)
      }
      ForEach(items) { item in
        Divider()
        HStack(spacing: 10) {
          CustomProfileMark(m: m, id: item.id)
            .foregroundStyle(item.online ? Color.green : .secondary).frame(width: 22)
          VStack(alignment: .leading, spacing: 2) {
            Text(item.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle).help(item.name)
            Text(item.id.kind + (item.id == m.recentID ? " · 최근 연결" : ""))
              .font(.caption).foregroundStyle(.secondary)
          }
          Spacer(minLength: 4)
          Text(item.status).font(.callout).foregroundStyle(item.online ? Color.green : .secondary)
          control(item)
        }.frame(minHeight: 36)
      }
    }
  }

  @ViewBuilder private func control(_ item: ProfileSummary) -> some View {
    if let action = m.quickAction(for: item.id) {
      Button(action == .blocked && !expanded ? "목록" : action.rawValue) {
        switch action {
        case .setup, .review:
          m.select(item.id)
          openApp()
        case .blocked: showList()
        default:
          Task { await m.performQuick(action, for: item.id) }
        }
      }
      .disabled(action == .blocked && expanded)
      .accessibilityLabel(item.name + " " + action.rawValue)
      .controlSize(.small).fixedSize()
    } else if !expanded {
      Text(item.status).foregroundStyle(.secondary).lineLimit(1)
    }
  }
}
