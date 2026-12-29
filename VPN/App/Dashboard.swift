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
      HStack(spacing: 12) {
        Text("VPN 프로필").font(.system(size: 18, weight: .semibold)).fixedSize()
        ViewThatFits {
          Text("\(m.activeCount)개 연결 · 전체 \(items.count)개").fixedSize()
          Text("\(m.activeCount)개 연결").fixedSize()
        }.font(.callout).foregroundStyle(.secondary)
        Spacer(minLength: 0)
        Button { m.beginAddition() } label: {
          Label("프로필 추가", systemImage: "plus")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white).padding(.horizontal, 14).frame(height: 35)
            .background(Color(rgb: 0x155ACF), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).fixedSize()
      }
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 10) { search.frame(minWidth: 180); filters }
        VStack(spacing: 10) { search; filters.frame(maxWidth: .infinity, alignment: .trailing) }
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

  private var search: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      TextField("이름 또는 VPN 유형 검색", text: $m.filter).textFieldStyle(.plain)
      if !m.filter.isEmpty {
        Button { m.filter = "" } label: { Image(systemName: "xmark.circle.fill") }
          .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("검색 지우기")
      }
    }
    .padding(.horizontal, 12).frame(height: 36).panel(10)
  }

  private var filters: some View {
    HStack(spacing: 10) {
      Button { m.favoritesOnly.toggle() } label: {
        Label("즐겨찾기", systemImage: m.favoritesOnly ? "star.fill" : "star")
          .foregroundStyle(m.favoritesOnly ? Color.vpn : Color.primary)
          .padding(.horizontal, 12).frame(height: 36)
          .background(Color.vpn.opacity(m.favoritesOnly ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 10))
          .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.13)) }
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain).help("즐겨찾기만 보기")
      .accessibilityAddTraits(m.favoritesOnly ? .isSelected : [])
      Picker("표시할 프로필", selection: $onlineOnly) {
        Text("전체").tag(false)
        Text("연결됨").tag(true)
      }.pickerStyle(.segmented).controlSize(.large).labelsHidden().frame(width: 162)
    }.fixedSize()
  }

  private func profile(_ item: ProfileSummary) -> some View {
    HStack(spacing: 12) {
      Button {
        m.select(item.id)
      } label: {
        HStack(spacing: 12) {
          CustomProfileMark(m: m, id: item.id).font(.system(size: 16))
            .foregroundStyle(item.online ? Color.online : Color.secondary).frame(width: 36, height: 36)
            .background((item.online ? Color.online : Color.secondary).opacity(0.08), in: RoundedRectangle(cornerRadius: 11))
          VStack(alignment: .leading, spacing: 4) {
            Text(item.name).font(.ui(size: 15, weight: .semibold)).truncationMode(.middle)
            Text(item.subtitle + (m.recentID == item.id ? " · 최근 연결" : ""))
              .font(.ui(size: 13)).foregroundStyle(.secondary)
          }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.horizontal, 5).frame(height: 55).modifier(Hover())
      }.buttonStyle(.plain).help(item.name + " 세부 설정")
        .contextMenu {
          Button("아이콘 변경…") { m.iconPicker = item.id }
          Button(item.starred ? "즐겨찾기 해제" : "즐겨찾기에 추가") { m.toggleFavorite(item.id) }
        }
      let favorite = item.starred ? "즐겨찾기 해제" : "즐겨찾기에 추가"
      Button { m.toggleFavorite(item.id) } label: {
        Image(systemName: item.starred ? "star.fill" : "star")
          .foregroundStyle(item.starred ? Color.orange : Color.secondary)
          .frame(width: 26, height: 30).contentShape(Rectangle())
      }.buttonStyle(.plain).help(favorite).accessibilityLabel(item.name + " " + favorite)
      ProfileSwitch(m: m, item: item, openApp: {})
        .frame(minWidth: 120, alignment: .trailing)
      Button { m.select(item.id) } label: {
        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
          .frame(width: 16, height: 30).contentShape(Rectangle())
      }.buttonStyle(.plain).help(item.name + " 세부 설정").accessibilityHidden(true)

    }.padding(.leading, 10).padding(.trailing, 16).frame(minHeight: 67)
  }
}
