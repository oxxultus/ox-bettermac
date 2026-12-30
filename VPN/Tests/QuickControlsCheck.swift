import SwiftUI

// Exercise key-window focus in isolation, without making this test app active.
private final class TileTestWindow: NSWindow {
  override var isKeyWindow: Bool { true }
  override var canBecomeKey: Bool { true }
}

// Only send events to this test window. Never move the pointer or activate another app.
@MainActor private func checkTilePress(_ model: Model) async throws {
  let online = model.quickProfiles.filter(\.online).map(\.id)
  let recent = model.recentID
  let screen = model.screen
  func testWindow() -> TileTestWindow {
    let window = TileTestWindow(contentRect: NSRect(x: -22000, y: -22000, width: 120, height: 110),
                                styleMask: .borderless, backing: .buffered, defer: false)
    window.alphaValue = 0.01
    return window
  }
  let window = testWindow()
  let reference = testWindow()
  defer { window.orderOut(nil); reference.orderOut(nil) }
  var actions = [String]()
  func tile(_ selected: Bool) -> some View {
    VPNQuickTile(model: model, selected: selected, showList: { actions.append("open") },
                 closeList: { actions.append("close") }) { _, status in
      Text(status).frame(width: 120, height: 110).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
  func click(_ type: NSEvent.EventType) {
    let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: 60, y: 55), modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
      context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    window.sendEvent(event)
  }
  // Compare with a standard button so the test follows the Mac's keyboard navigation setting.
  reference.contentView = NSHostingView(rootView: Button("VPN") {}.buttonStyle(.plain))
  reference.orderFrontRegardless()
  let host = NSHostingView(rootView: tile(false))
  window.contentView = host
  window.orderFrontRegardless()
  for selected in [false, true] {
    host.rootView = tile(selected)
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(100))
    let nativeFocus = reference.firstResponder === reference
    precondition((window.firstResponder === window) == nativeFocus, "VPN stole initial focus")
    click(.leftMouseDown)
    try await Task.sleep(for: .milliseconds(50))
    click(.leftMouseUp)
    try await Task.sleep(for: .milliseconds(100))
    precondition((window.firstResponder === window) == nativeFocus, "VPN added a mouse focus ring")
    precondition(actions == (selected ? ["open", "close"] : ["open"]), "Only toggle the VPN list")
    precondition(model.quickProfiles.filter(\.online).map(\.id) == online)
    precondition(model.recentID == recent && model.screen == screen)
  }
}

@MainActor func checkQuickVPN(_ bytes: Data) async throws {
  let suite = "BetterMacVPNTest." + UUID().uuidString
  let defaults = UserDefaults(suiteName: suite)!
  defer { defaults.removePersistentDomain(forName: suite) }
  let store = TestStore(bytes: bytes)
  let first = Profile(id: UUID(), name: "First", starred: false, plan: try Plan.inspect(bytes))
  let other = Profile(id: UUID(), name: "Other", starred: false, plan: first.plan)
  try store.insert(first, config: bytes)
  try store.insert(other, config: bytes)
  let l2tp = TestL2TP()
  let vpn = TestVPN()
  let favorites = TestFavorites()
  let mesh = TestMesh(Tailnet(state: .stopped, name: "Test", local: nil, peers: [], warnings: 0))
  func create() -> Model {
    Model(store: store, vpn: vpn, mesh: mesh, l2tp: l2tp, installer: TestInstaller(),
          favoriteStore: favorites, recentDefaults: defaults)
  }
  let model = create()
  await model.start()
  precondition(model.activeCount == 0 && model.activeWarnings.isEmpty && model.report.count > 0,
               "Dormant overlaps never light the notch or produce an active warning")
  let wg = ProfileID.wireGuard(other.id)
  precondition(model.quickStatus == "꺼짐" && model.quickAction(for: wg) == .setup)
  await model.performQuick(.connect, for: wg)
  precondition(vpn.starts == 0 && model.recentID == nil)
  await model.checkExtension()
  await model.performQuick(.connect, for: wg)
  precondition(vpn.starts == 1 && model.recentID == wg && model.quickStatus == "1개 연결")
  try await checkTilePress(model)
  precondition(model.quickAction(for: .wireGuard(first.id)) == .blocked)
  await model.performQuick(.connect, for: .wireGuard(first.id))
  await model.performQuick(.connect, for: wg)
  precondition(vpn.starts == 1 && model.link == .online)
  await l2tp.set([L2TPProfile(id: "side", name: "Research", state: .connected, routes: ["10.24.0.0/24"])])
  await model.refreshL2TP()
  precondition(model.activeCount == 2 && model.activeReport.count == 1)
  precondition(model.quickStatus == "2개 연결")
  try await checkTilePress(model)
  precondition(model.activeWarnings.first?.contains("Research") == true)
  precondition(model.activeWarnings.first?.contains("Other") == true)
  let firstID = ProfileID.wireGuard(first.id)
  let side = ProfileID.l2tp("side")
  let original = [firstID, wg, side, .tailscale]
  precondition(model.quickProfiles.map(\.id) == original)
  model.toggleFavorite(.tailscale)
  model.toggleFavorite(side)
  precondition(model.quickProfiles.map(\.id) == [side, .tailscale, firstID, wg])
  precondition(model.quickProfiles.filter { $0.matches("", onlineOnly: true) }.map(\.id) == [side, wg])
  model.filter = "wireguard"
  model.toggleFavorite(wg)
  precondition(model.filter == "wireguard" && model.screen == .home)
  precondition(model.quickProfiles.filter { $0.matches(model.filter, onlineOnly: false) }.map(\.id) == [wg, firstID])
  precondition(model.quickProfiles.filter { $0.matches(model.filter, onlineOnly: true) }.map(\.id) == [wg])
  model.toggleFavorite(side)
  precondition(model.quickProfiles.map(\.id) == [wg, .tailscale, firstID, side])
  precondition(model.activeCount == 2 && model.recentID == wg && vpn.starts == 1)
  model.filter = "missing"
  precondition(!model.quickProfiles.contains { $0.matches(model.filter, onlineOnly: false) })
  precondition(model.activeCount == 2 && model.recentID == wg)
  await model.performQuick(.disconnect, for: wg)
  precondition(model.activeCount == 1 && model.activeWarnings.isEmpty && model.recentID == wg)
  precondition(model.link == .idle && model.quickStatus == "1개 연결",
               "The inactive recent profile must not hide a different live VPN")
  await model.performQuick(.disconnect, for: wg)
  await l2tp.set([L2TPProfile(id: "side", name: "Research", state: .connecting)])
  await model.refreshL2TP()
  precondition(model.activeCount == 0 && model.quickStatus == "연결 중" && model.recentID == wg,
               "A connecting profile must be visible even when it is not the most recent VPN")
  await l2tp.set([])
  await model.refreshL2TP()
  precondition(model.quickStatus == "꺼짐")
  precondition(model.activeCount == 0 && model.quickAction(for: wg) == .connect)
  await model.performQuick(.connect, for: wg)
  precondition(model.activeCount == 1 && model.recentID == wg)
  await model.performQuick(.disconnect, for: wg)
  precondition(model.link == .idle && model.recentID == wg)
  let reopened = create()
  await reopened.start()
  precondition(reopened.quickProfiles.map(\.id) == [wg, .tailscale, firstID])
  reopened.toggleFavorite(wg)
  reopened.toggleFavorite(.tailscale)
  precondition(reopened.quickProfiles.map(\.id) == [firstID, wg, .tailscale])
  print("Passed: VPN favorites pin in place, retain filters and connection, persist and unpin")
  await reopened.checkExtension()
  try await checkTilePress(reopened)
  precondition(reopened.recentID == wg && vpn.starts == 2)
  reopened.remove(other)
  precondition(reopened.quickAction(for: wg) == nil && reopened.recentID == nil)
  await reopened.performQuick(.connect, for: wg)
  precondition(vpn.starts == 2)
  await reopened.performQuick(.connect, for: .tailscale)
  precondition(reopened.recentID == .tailscale && reopened.meshOn)
  await reopened.performQuick(.disconnect, for: .tailscale)
  precondition(!reopened.meshOn && reopened.recentID == .tailscale)
  let service = ProfileID.l2tp("demo")
  await l2tp.set([L2TPProfile(id: "demo", name: "Example", state: .disconnected, routes: ["10.24.0.0/24"])])
  await reopened.refreshL2TP()
  await reopened.performQuick(.connect, for: service)
  precondition(reopened.recentID == .tailscale, "Submission does not prove connection")
  await l2tp.set([L2TPProfile(id: "demo", name: "Example", state: .connected, routes: ["10.24.0.0/24"])])
  await reopened.refreshL2TP()
  precondition(reopened.recentID == service && reopened.quickAction(for: service) == .disconnect)
  precondition(reopened.quickAction(for: .wireGuard(first.id)) == .review)
  await reopened.performQuick(.connect, for: .wireGuard(first.id))
  precondition(vpn.starts == 2)
  await reopened.performQuick(.disconnect, for: service)
  let commands = await l2tp.commands
  precondition(commands.map(\.action) == [.connect, .disconnect])
  print("Passed: notch VPN disclosure (0/1/2 connections), profile actions, persisted success, deletion, stale clicks and overlapping routes")
}
