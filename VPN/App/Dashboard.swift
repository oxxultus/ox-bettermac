import SwiftUI

struct Dashboard: View {
  @ObservedObject var m: Model
  @State private var onlineOnly = false

  var body: some View {
    let items = m.quickProfiles
    let filtered = Set(m.sidebarProfiles.map(\.id))
    let searching = !m.filter.isEmpty || m.favoritesOnly
    let visible = items.filter { filtered.contains($0.id) && (!onlineOnly || $0.online) }
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        TextField("이름 또는 VPN 유형 검색", text: $m.filter).textFieldStyle(.roundedBorder)
        Toggle(isOn: $m.favoritesOnly) {
          Label("즐겨찾기만", systemImage: m.favoritesOnly ? "star.fill" : "star")
        }.toggleStyle(.button).labelStyle(.iconOnly).help("즐겨찾기만 보기")
        Picker("표시할 프로필", selection: $onlineOnly) {
          Text("전체 \(items.count)").tag(false)
          Text("연결 \(m.activeCount)").tag(true)
        }.pickerStyle(.segmented).labelsHidden().fixedSize()
      }
      if case .failed = m.l2tp {
        HStack {
          Label("macOS VPN 목록을 읽지 못해 일부 프로필이 빠졌어요.", systemImage: "exclamationmark.circle")
          Spacer()
          Button("다시 시도") { Task { await m.refreshL2TP() } }
        }.foregroundStyle(.secondary)
      }
      ActiveRoutes(m: m, openApp: {})
      if m.isReadingProfiles && visible.isEmpty {
        LoadingSkeleton(.profiles)
      } else if visible.isEmpty {
        VStack(spacing: 10) {
          if onlineOnly || searching {
            Text(searching ? "검색 조건에 맞는 프로필이 없습니다." : "현재 연결된 프로필이 없어요.")
            Button("전체 보기") { onlineOnly = false; m.favoritesOnly = false; m.filter = "" }
          } else {
            Image(systemName: "shield").font(.title2)
            Text("프로필 추가에서 WireGuard 설정 파일을 가져오거나 L2TP/IPsec 정보를 입력하세요.")
              .multilineTextAlignment(.center)
          }
        }.foregroundStyle(.secondary).padding(16).frame(maxWidth: .infinity, minHeight: 128).panel()
      } else {
        LazyVStack(spacing: 0) {
          ForEach(visible) { item in
            if item.id != visible.first?.id {
              Divider().padding(.leading, 68).padding(.trailing, 14)
            }
            profile(item)
          }
          if m.isReadingProfiles { LoadingSkeleton(.pendingRow) }
        }.padding(.vertical, 5).panel()
      }
    }.revealWhenLoaded(m.isReadingProfiles)
  }

  private func profile(_ item: ProfileSummary) -> some View {
    HStack(spacing: 12) {
      Button {
        m.select(item.id)
      } label: {
        HStack(spacing: 12) {
          CustomProfileMark(m: m, id: item.id).font(.system(size: 16))
            .foregroundStyle(item.online ? Color.online : Color.vpn).frame(width: 36, height: 36)
            .background((item.online ? Color.online : Color.vpn).opacity(0.08), in: RoundedRectangle(cornerRadius: 11))
          VStack(alignment: .leading, spacing: 4) {
            Text(item.name).font(.ui(size: 14, weight: .medium)).truncationMode(.middle)
            Text(item.subtitle + (m.recentID == item.id ? " · 최근 연결" : ""))
              .font(.ui(size: 12)).foregroundStyle(.secondary)
          }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
          if item.starred { Image(systemName: "star.fill").foregroundStyle(.secondary) }
          Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }.padding(.horizontal, 5).frame(height: 55).modifier(Hover())
      }.buttonStyle(.plain).help(item.name + " 세부 설정")
        .contextMenu {
          Button("아이콘 변경…") { m.iconPicker = item.id }
          Button(item.starred ? "즐겨찾기 해제" : "즐겨찾기에 추가") { m.toggleFavorite(item.id) }
        }
      ProfileSwitch(m: m, item: item, openApp: {})
    }.padding(.leading, 10).padding(.trailing, 16).frame(height: 62)
  }
}
