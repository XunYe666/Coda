import SwiftUI

// The same library page is used by phone tabs and compact windows.

struct LibraryView: View {
    @Binding var showLogin: Bool
    @Environment(\.openDestination) private var openDestination
    @EnvironmentObject private var account: AccountStore
    @ObservedObject private var aggregate = AggregateMode.shared
    @State private var showSettings = false
    @State private var statistics: ProfileStatistics?

    var phoneLayout = PhonePageLayout()
    private var isPhone: Bool { phoneLayout.isEnabled }

    var body: some View {
        libraryPage
        .textCase(nil)
        .appTabRootNavigationTitle(String(localized: "我的"))
        .panelRefresh(key: "ios-library:\(account.sessionRevision):\(account.libraryRevision):\(SidebarResources.playbackRevision)") { force in
            async let saved: Void = AggregateCollections.shared.refresh(force: force)
            await refresh(force: force)
            await saved
        }
        .task(id: account.authenticatedAccountID) { await loadStatistics() }
        #if os(iOS)
        // Full-bleed header: no nav-bar mask over the background image.
        .modifier(LibraryTopMaskHidden(enabled: isPhone))
        #endif
        .toolbar {
            if isPhone {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("设置")
                }
            }
        }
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

    private func refresh(force: Bool) async {
        if account.provider.supports(.profileStatistics), account.authenticatedAccountID != nil {
            if isPhone { await account.refreshSublists(force: force) }
            return
        }
        await account.refreshLibrary(force: force)
        if account.provider.supports(.collectionArtists) { await account.refreshSublists(force: force) }
    }

    private var libraryPage: some View {
        let entries = LibraryAccountEntry.enabled
        return ProfileDetailPage(artworkBackdropURL: isPhone ? nil : entries.first?.avatarURL,
                                 usesArtworkBackdrop: !isPhone) {
            // Its own stack, so the title can lift it on phone/compact; same spacing as the page's.
            VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                if isPhone {
                    // No big 我的 title: the profile header's background
                    // runs full-bleed under the status bar, like the
                    // official app; the gear stays in the toolbar over it.
                    // Tabs sit right under the header background, like the
                    // official page, instead of a full section gap below it.
                    VStack(alignment: .leading, spacing: 6) {
                        mineHeader
                        mineTabs
                            .padding(.horizontal, phoneLayout.contentInset)
                    }
                } else {
                    // The section spacing, then the account header's top padding.
                    AppTabRootTitleHeader(pageGapBelow: Theme.Spacing.section + Theme.Spacing.component)
                    accountHeader
                        .padding(.horizontal, phoneLayout.contentInset)
                        .padding(.top, Theme.Spacing.component)
                }
                LocalPlaylistsSection()
                    .padding(.horizontal, phoneLayout.contentInset)
                if !aggregate.providers.isEmpty { AggregateLibrarySections() }
                PlayerClearanceSpacer()
            }
            .appTabRootTitleLift()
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
            onCollections: { openPhoneShortcut(.collections, requiresLogin: false) },
            extras: profileExtras.filter { $0.icon != "star" }
        )
    }

    /// 音乐 is this page's playlist list; 播客 opens the podcast page (the
    /// 网易云播客 plugin's shelves). FM stays on the home page's 私人FM entry,
    /// and the listening report stays on the header's 听歌报告 capsule.
    private var mineTabs: some View {
        HStack(spacing: Theme.Spacing.group) {
            mineTab(title: "音乐", isSelected: true) {}
            mineTab(title: "播客", isSelected: false) { openDestination(.podcast) }
            Spacer(minLength: 0)
        }
        .aboveHorizontalScroller()
    }

    private func mineTab(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Text(title)
                    .font(.app(size: 17, weight: isSelected ? .bold : .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                Rectangle()
                    .fill(isSelected ? Color.primary : Color.clear)
                    .frame(width: 28, height: 3)
            }
            .frame(minHeight: 44)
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


#if os(iOS)
/// Hides the navigation bar background and the iOS 26 scroll-edge
/// mask so the profile header image shows through to the status bar.
private struct LibraryTopMaskHidden: ViewModifier {
    let enabled: Bool
    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            if #available(iOS 26.0, *) {
                content
                    .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
                    .scrollEdgeEffectHidden(true, for: .top)
            } else if #available(iOS 18.0, *) {
                content.toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            } else {
                content.toolbarBackground(.hidden, for: .navigationBar)
            }
        } else {
            content
        }
    }
}
#endif
