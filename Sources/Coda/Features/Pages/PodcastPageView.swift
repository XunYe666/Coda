import SwiftUI

/// The 播客 tab of the profile page: the 网易云播客 plugin's own shelves
/// (推荐 / 热门 / 分类 / 最新单集, whatever its home feed returns) plus a
/// 我的订阅 entry into its library. The plugin is a regular platform
/// (`podcast`); without it installed and enabled this page only explains
/// where to get it — no placeholder content.
struct PodcastPageView: View {
    /// The source id the 网易云播客 plugin registers.
    private static let provider = MusicProvider(rawValue: "podcast")!

    @ObservedObject private var manager = PluginManager.shared
    @ObservedObject private var mode = AggregateMode.shared
    @Environment(\.openDestination) private var openDestination

    var body: some View {
        // Registration itself is not observable; plugin status changes are,
        // and they bracket registration, so reading them re-renders this page
        // once the plugin finishes starting.
        let _ = manager.statuses
        let provider = Self.provider
        return Group {
            if PlatformRegistry.isServed(provider) {
                let userID = mode.userID(of: provider) ?? AggregateProviderHome.guestID
                PodcastFeedView(provider: provider, userID: userID)
                    .id(userID)
            } else {
                notInstalled
            }
        }
        .navigationTitle("播客")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private var notInstalled: some View {
        VStack(spacing: Theme.Spacing.section) {
            EmptyStateView(
                icon: "antenna.radiowaves.left.and.right",
                title: "还没装网易云播客插件",
                subtitle: "到插件设置里从「锅小洋的coda插件源」安装并启用「网易云播客」后，这里会显示推荐、热门节目和你的订阅。"
            )
            Button {
                openDestination(.settings(.plugins))
            } label: {
                Text("去插件设置")
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderedProminent)
            PlayerClearanceSpacer()
        }
        .padding(.horizontal, Theme.Layout.contentInset)
    }
}

/// One platform's home shelves, held by this page alone: the podcast
/// provider need not be among the aggregated home's browsing providers.
private struct PodcastFeedView: View {
    let provider: MusicProvider
    @StateObject private var home: AggregateProviderHome
    @State private var loaded = false
    @Environment(\.openDestination) private var openDestination

    init(provider: MusicProvider, userID: String) {
        self.provider = provider
        _home = StateObject(wrappedValue: AggregateProviderHome(provider: provider, userID: userID))
    }

    var body: some View {
        let sections = AggregateSection.all(in: [home], featured: [])
        return ScenePreservingScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                subscriptionsRow
                if sections.isEmpty {
                    if loaded {
                        Text("暂无节目，下拉刷新试试")
                            .font(Theme.Typography.secondary)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 160)
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity, minHeight: 160)
                    }
                } else {
                    ForEach(sections) { section in
                        AggregateSectionView(section: section)
                            .equatable()
                    }
                }
                PlayerClearanceSpacer()
            }
            .padding(.top, Theme.Spacing.component)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .panelRefresh(key: "podcast:\(home.id)") { force in
            await home.load(force: force)
        }
        .task {
            await home.load(force: false)
            loaded = true
        }
    }

    /// Above the first horizontal shelf, so it needs the iOS 16 hit-test lift.
    private var subscriptionsRow: some View {
        Button {
            openDestination(.platformPlaylists(provider))
        } label: {
            HStack(spacing: Theme.Spacing.component) {
                Image(systemName: "rectangle.stack")
                    .foregroundStyle(Theme.accent)
                Text("我的订阅")
                    .font(Theme.Typography.sectionTitle.bold())
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, Theme.Layout.contentInset)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .aboveHorizontalScroller()
    }
}
