import SwiftUI

// The same library page is used by phone tabs and compact windows.

struct LibraryView: View {
    @Binding var showLogin: Bool
    @Environment(\.openDestination) private var openDestination
    @EnvironmentObject private var account: AccountStore
    @ObservedObject private var aggregate = AggregateMode.shared
    @ObservedObject private var collections = AggregateCollections.shared
    /// Which of the phone tabs shows below the header. 播客 is not here:
    /// it pushes the podcast page instead of switching in place.
    private enum MineTab { case music, report }
    @State private var mineTab: MineTab = .music
    @State private var showSettings = false
    @State private var statistics: ProfileStatistics?
    /// Grey header's bottom edge, so the bar icons flip from white to
    /// primary once the white sheet scrolls under them.
    @State private var mineHeaderBottom: CGFloat = .greatestFiniteMagnitude
    private var barIconColor: Color { mineHeaderBottom > 120 ? .white : .primary }

    var phoneLayout = PhonePageLayout()
    private var isPhone: Bool { phoneLayout.isEnabled }

    var body: some View {
        Group {
            if isPhone {
                // No large title or gear button: the grey header runs to the
                // top and the bar carries 汉堡 / 搜索 / … in white, like the
                // official app's 「我的」 page.
                libraryPage
                    .navigationTitle("")
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbarColorScheme(mineHeaderBottom > 120 ? .dark : .light, for: .navigationBar)
                    #endif
                    .compatHiddenToolbarBackground()
                    .toolbar { phoneToolbar }
            } else {
                libraryPage
                    .appTabRootNavigationTitle(String(localized: "我的"))
            }
        }
        .textCase(nil)
        .panelRefresh(key: "ios-library:\(account.sessionRevision):\(account.libraryRevision):\(SidebarResources.playbackRevision)") { force in
            async let saved: Void = AggregateCollections.shared.refresh(force: force)
            await refresh(force: force)
            await saved
        }
        .task(id: account.authenticatedAccountID) { await loadStatistics() }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .navigationTitle("设置")
                    .navigationDestination(for: Destination.self) { destination in
                        // Settings only links to its own pages; the rest goes through openDestination below.
                        if case .settings(let page) = destination { SettingsPageView(page: page) }
                    }
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") {
                                showSettings = false
                            }
                        }
                    }
            }
            .modifier(SettingsDestinationRouting { destination in
                showSettings = false
                openDestination(destination)
            })
        }
    }

    @ToolbarContentBuilder
    private var phoneToolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button { showSettings = true } label: {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(barIconColor)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("设置")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { openDestination(.search("")) } label: {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(barIconColor)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("搜索")
            Menu {
                Button { showSettings = true } label: { Label("设置", systemImage: "gearshape") }
                Button { openPhoneShortcut(.listeningReport, requiresLogin: false) } label: {
                    Label("听歌报告", systemImage: "chart.pie")
                }
                if account.provider.supports(.playRanking) {
                    Button { openPhoneShortcut(.playRanking) } label: {
                        Label("播放排行", systemImage: "chart.bar")
                    }
                }
                if !aggregate.providers.isEmpty {
                    Button { openPhoneShortcut(.collections, requiresLogin: false) } label: {
                        Label("我的收藏", systemImage: "star")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .rotationEffect(.degrees(90))
                    .foregroundStyle(barIconColor)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("更多操作")
        }
    }

    private func refresh(force: Bool) async {
        if account.provider.supports(.profileStatistics), account.authenticatedAccountID != nil {
            if isPhone { await account.refreshSublists(force: force) }
            return
        }
        await account.refreshLibrary(force: force)
        if account.provider.supports(.collectionArtists) { await account.refreshSublists(force: force) }
    }

    @ViewBuilder
    private var libraryPage: some View {
        if isPhone {
            // Full-bleed grey header, then the white sheet (tabs + playlists)
            // overlapping its foot with rounded top corners.
            ScenePreservingScrollView {
                VStack(spacing: 0) {
                    mineHeader
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY }
                            action: { mineHeaderBottom = $0 }
                    VStack(spacing: 0) {
                        mineTabs
                        Divider()
                        if mineTab == .report {
                            mineReportStats
                        } else if !aggregate.providers.isEmpty {
                            AggregateLibrarySections(
                                sectionSpacing: 4,
                                neteasePhone: true,
                                listenSongs: statistics?.listenSongs,
                                onPlayRanking: account.provider.supports(.playRanking)
                                    ? { openPhoneShortcut(.playRanking) } : nil)
                                .padding(.top, 10)
                        }
                        PlayerClearanceSpacer()
                    }
                    .background(Platform.windowBackgroundColor,
                                in: UnevenRoundedRectangle(topLeadingRadius: 16, topTrailingRadius: 16,
                                                           style: .continuous))
                    .padding(.top, -16)
                }
            }
        } else {
            let entries = LibraryAccountEntry.enabled
            ProfileDetailPage(artworkBackdropURL: entries.first?.avatarURL,
                              usesArtworkBackdrop: true) {
                VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                    AppTabRootTitleHeader(pageGapBelow: Theme.Spacing.section + Theme.Spacing.component)
                    accountHeader
                        .padding(.horizontal, phoneLayout.contentInset)
                        .padding(.top, Theme.Spacing.component)
                    if !aggregate.providers.isEmpty { AggregateLibrarySections() }
                    PlayerClearanceSpacer()
                }
                .appTabRootTitleLift()
            }
        }
    }

    /// NetEase-style profile header on phone; the wide layout keeps the
    /// original account header above.
    private var mineHeader: some View {
        NetEaseMineHeader(
            entries: LibraryAccountEntry.enabled,
            statistics: statistics,
            hasCloud: aggregate.hasCloud,
            onLogin: { showLogin = true },
            onRecents: { openPhoneShortcut(.recents, requiresLogin: false) },
            onDownloads: { openPhoneShortcut(.downloaded, requiresLogin: false) },
            onCloud: { openPhoneShortcut(.cloud) },
            onCollections: { openPhoneShortcut(.collections, requiresLogin: false) }
        )
    }

    /// 音乐 is this page's playlist list and 听歌报告 swaps the statistics
    /// in below the same header; 播客 opens the podcast page (the 网易云播客
    /// plugin's shelves). FM stays on the home page's 私人FM entry.
    private var mineTabs: some View {
        HStack(spacing: 0) {
            mineTab(title: "音乐", isSelected: mineTab == .music) { mineTab = .music }
            mineTab(title: "播客", isSelected: false) { openDestination(.podcast) }
            mineTab(title: "听歌报告", isSelected: mineTab == .report, fontSize: 16) {
                mineTab = .report
            }
        }
        .padding(.top, 6)
        .aboveHorizontalScroller()
    }

    /// The 听歌报告 tab: account counts the platforms report, then the
    /// listening report's own statistics embedded (period picker, hero,
    /// trend, hours, top songs/artists), and a way to the full page.
    private var mineReportStats: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.section) {
            if !accountStatCells.isEmpty {
                ReportCard {
                    HStack(spacing: 0) {
                        ForEach(Array(accountStatCells.enumerated()), id: \.offset) { _, cell in
                            VStack(spacing: 2) {
                                Text(cell.value)
                                    .font(.appText(.title3, weight: .bold))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                Text(cell.label)
                                    .font(.appText(.caption))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(.horizontal, phoneLayout.contentInset)
                .padding(.top, Theme.Spacing.component)
            }
            ListeningReportView(embedded: true)
            Button { openPhoneShortcut(.listeningReport, requiresLogin: false) } label: {
                HStack {
                    Text("查看完整听歌报告")
                        .font(.appText(.subheadline, weight: .medium))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.appText(.caption, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, Theme.Spacing.component)
                .frame(height: 48)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous)
                    .fill(.quaternary.opacity(0.45)))
                .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, phoneLayout.contentInset)
        }
    }

    /// Real counts only: a cell appears when its source reported a value.
    private var accountStatCells: [(value: String, label: String)] {
        var cells: [(String, String)] = []
        if let listenSongs = statistics?.listenSongs {
            cells.append(("\(listenSongs.formatted())", String(localized: "累计听歌")))
        }
        let playlistCount = statistics?.profile?.playlistCount
            ?? aggregate.providers.reduce(0) { $0 + aggregate.playlists(of: $1).count }
        if playlistCount > 0 {
            cells.append(("\(playlistCount)", String(localized: "歌单")))
        }
        if !collections.albums.isEmpty {
            cells.append(("\(collections.albums.count)", String(localized: "收藏专辑")))
        }
        if !collections.artists.isEmpty {
            cells.append(("\(collections.artists.count)", String(localized: "关注歌手")))
        }
        if let follows = statistics?.profile?.follows {
            cells.append(("\(follows)", String(localized: "关注")))
        }
        if let followeds = statistics?.profile?.followeds {
            cells.append(("\(followeds)", String(localized: "粉丝")))
        }
        return Array(cells.prefix(4))
    }

    private func mineTab(title: String, isSelected: Bool, fontSize: CGFloat = 17,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Text(title)
                    .font(.app(size: fontSize, weight: isSelected ? .bold : .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                Rectangle()
                    .fill(isSelected ? Color.primary : Color.clear)
                    .frame(width: 28, height: 3)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Level / follows / followers / listened count for the header, only
    /// where the platform reports them; nothing is invented when absent.
    @MainActor
    private func loadStatistics() async {
        guard account.provider.supports(.profileStatistics),
              let uid = account.authenticatedAccountID else {
            statistics = nil
            return
        }
        let fetched = try? await MusicLibrary.profileStatistics(uid: uid)
        guard !Task.isCancelled, account.authenticatedAccountID == uid else { return }
        statistics = fetched
    }

    private var accountHeader: some View {
        LibraryAccountHeader(
            entries: LibraryAccountEntry.enabled,
            hasCloud: aggregate.hasCloud,
            onLogin: { showLogin = true },
            onCloud: { openPhoneShortcut(.cloud) },
            onRecents: { openPhoneShortcut(.recents, requiresLogin: false) },
            onDownloads: { openPhoneShortcut(.downloaded, requiresLogin: false) },
            extras: profileExtras
        )
    }

    private func openPhoneShortcut(_ destination: Destination, requiresLogin: Bool = true) {
        if requiresLogin && !account.hasAuthCookie {
            showLogin = true
        } else {
            openDestination(destination)
        }
    }

    private var profileExtras: [LibraryShortcut] {
        var extras: [LibraryShortcut] = []
        if !aggregate.providers.isEmpty {
            extras.append(LibraryShortcut(title: String(localized: "我的收藏"), icon: "star") {
                openPhoneShortcut(.collections, requiresLogin: false)
            })
        }
        if account.provider.supports(.playRanking), isPhone {
            extras.append(LibraryShortcut(title: String(localized: "播放排行"), icon: "chart.bar") {
                openPhoneShortcut(.playRanking)
            })
        }
        extras.append(LibraryShortcut(title: String(localized: "听歌报告"), icon: "chart.pie") {
            openPhoneShortcut(.listeningReport, requiresLogin: false)
        })
        return extras
    }
}

/// Hands the settings sheet a navigation action that stays equal across body
/// passes. The router is held here, not as `LibraryView`'s own `@State`:
/// `LibraryView` is a tab root rebuilt on every window body pass, and a fresh
/// reference-typed initial value made each copy differ from the last. The
/// iOS 26 TabView then reconfigured itself on every pass, swapping in a new,
/// still empty mini player accessory, so opening the player found no zoom
/// source and grew it out of the middle of the screen.
private struct SettingsDestinationRouting: ViewModifier {
    let handler: (Destination) -> Void
    @State private var router = DestinationRouter()

    func body(content: Content) -> some View {
        content.environment(\.openDestination, router.action(handler))
    }
}
