import SwiftUI

/// Recommendations of every enabled platform on one page.
struct AggregateHomeView: View {
    private var phoneLayout = PhonePageLayout()
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var mode = AggregateMode.shared
    @StateObject private var model = AggregateHomeModel.shared
    @ObservedObject private var accounts = MusicAccountManager.shared
    @Environment(\.openDestination) private var openDestination
    /// Selected home platform (raw value); empty = first browsing platform.
    @AppStorage("home.selectedProvider") private var selectedProviderRaw = ""

    private var selectedProvider: MusicProvider? {
        mode.browsingProviders.first { $0.rawValue == selectedProviderRaw }
            ?? mode.browsingProviders.first
    }
    private var visibleHomes: [AggregateProviderHome] {
        guard let selectedProvider else { return model.homes }
        return model.homes.filter { $0.provider == selectedProvider }
    }

    private var providerKey: String {
        mode.browsingProviders.map { "\($0.rawValue):\(mode.userID(of: $0) ?? "")" }.joined(separator: "|")
    }

    /// The liked library arrives after the page; similar songs wait for it.
    private var likedKey: String {
        mode.browsingProviders.map { "\($0.rawValue):\(mode.likedIDs(of: $0).isEmpty)" }.joined(separator: "|")
    }

    var body: some View {
        let slots = model.featureSlots.filter { $0.feature?.provider == selectedProvider }
        let featured = Set(slots.compactMap { $0.feature?.playlistID })
        ScenePreservingScrollView {
            // The title stays outside the lazy stack: once unloaded it could no
            // longer report that it has scrolled away.
            VStack(alignment: .leading, spacing: HomeLayout.sectionSpacing) {
                AppTabRootTitleHeader(pageGapBelow: HomeLayout.sectionSpacing + 8)
                PageSectionStack(spacing: HomeLayout.sectionSpacing) {
                    if mode.browsingProviders.isEmpty {
                        emptyPage
                    } else {
                        platformPicker
                        if phoneLayout.isEnabled {
                            NetEaseHomeHeader(providers: selectedProvider.map { [$0] } ?? mode.browsingProviders,
                                              contentInset: phoneLayout.contentInset) { destination in
                                openDestination(destination)
                            }
                            .pageSection(kind: "home-netease-header", estimatedHeight: 280)
                        }
                        AggregateFeaturedRow(slots: slots, resetKey: providerKey)
                            .equatable()
                            .pageSection(kind: "home-featured", estimatedHeight: phoneLayout.isEnabled ? 215 : 380)
                            .pageHeaderTopPadding(8)
                        // One flat list, one view per section: platforms that expand into a
                        // changing number of rows make the lazy stack lose track of its rows.
                        ForEach(AggregateSection.all(in: visibleHomes, featured: featured)) { section in
                            AggregateSectionView(section: section)
                                .equatable()
                                .pageSection(kind: section.kind, estimatedHeight: section.estimatedHeight(phone: phoneLayout.isEnabled))
                        }
                    }
                    PlayerClearanceSpacer()
                }
            }
            .pageHeaderTopPadding(phoneLayout.contentInset - 8)
            .appTabRootTitleLift(pageTopPadding: phoneLayout.contentInset - 8)
            .padding(.bottom, phoneLayout.contentInset - 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .environment(\.denseTrackRows, true)
        .background(Theme.LikedMusic.background(colorScheme))
        .appTabRootNavigationTitle(String(localized: "首页"))
        .task(id: likedKey) {
            for home in model.homes { await home.loadSuggestions(force: false) }
        }
        .onChange(of: mode.browsingProviders) { _ in model.sync() }
        .panelRefresh(key: "aggregate-home:\(providerKey)") { force in
            async let library: Void = mode.refresh(force: force)
            await model.load(force: force)
            await library
        }
    }

    /// Platform selector: home shows one platform at a time.
    private var platformPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(mode.browsingProviders, id: \.rawValue) { provider in
                    Button { withAnimation(.snappy) { selectedProviderRaw = provider.rawValue } } label: {
                        Text(provider.name)
                            .font(.appText(.subheadline, weight: .semibold))
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .foregroundStyle(selectedProvider == provider ? .white : .primary)
                            .background(selectedProvider == provider ? Color.red : Color.secondary.opacity(0.15),
                                        in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, phoneLayout.contentInset)
        }
    }

    private var emptyPage: some View {
        Text("无内容")
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 360)
    }
}

/// 「专属精选推荐」: one row of tall cards across all platforms.
private struct AggregateFeaturedRow: View, Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.slots == rhs.slots && lhs.resetKey == rhs.resetKey
    }

    private let slots: [AggregateFeatureSlot]
    private let resetKey: String
    private var phoneLayout = PhonePageLayout()
    /// Phone cards match the official app's 甄选歌单 covers; wide layouts
    /// keep the tall editorial card.
    private var cardWidth: CGFloat { phoneLayout.isEnabled ? HomeLayout.phoneCoverSize : FeaturedCard.width }
    private var cardHeight: CGFloat { phoneLayout.isEnabled ? 168 : FeaturedCard.height }

    /// Before the first platform's page exists, the row is all placeholders.
    init(slots: [AggregateFeatureSlot], resetKey: String) {
        self.slots = slots.isEmpty ? (0..<5).map { .placeholder(id: "initial\($0)") } : slots
        self.resetKey = resetKey
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.control) {
            Text("专属精选推荐")
                .font(Theme.Typography.sectionTitle.bold())
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, phoneLayout.contentInset)
            HorizontalPagingScrollView(itemCount: slots.count, resetKey: resetKey,
                                       pageSize: 10, horizontalInset: phoneLayout.contentInset,
                                       spacing: phoneLayout.isEnabled ? 10 : Theme.Spacing.control,
                                       paginatesLocally: false) { visibleCount in
                LazyHStack(spacing: phoneLayout.isEnabled ? 10 : Theme.Spacing.control) {
                    ForEach(slots.prefix(visibleCount)) { slot in
                        if let feature = slot.feature {
                            AggregateFeatureCard(feature: feature)
                                .equatable()
                        } else {
                            SkeletonView(cornerRadius: phoneLayout.isEnabled
                                         ? HomeLayout.phoneCoverCornerRadius : Theme.Radius.cover)
                                .frame(width: cardWidth, height: cardHeight)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("正在加载推荐卡片")
                        }
                    }
                }
                .frame(height: cardHeight)
            } placeholder: {
                EmptyView()
            }
            .compatScrollClipDisabled()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("aggregateFeaturedRow")
    }
}

private struct AggregateFeatureCard: View, Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.feature == rhs.feature }

    let feature: AggregateFeature
    @Environment(\.openDestination) private var openDestination
    private var phoneLayout = PhonePageLayout()
    @State private var isHovering = false
    @State private var hoverExit: Task<Void, Never>?
    private let player = PlayerService.shared

    init(feature: AggregateFeature) { self.feature = feature }

    var body: some View {
        Button(action: open) {
            if phoneLayout.isEnabled {
                phoneCard
            } else {
                FeaturedCard(provider: feature.provider, coverURL: feature.coverURL, headline: feature.headline,
                             caption: feature.caption, detail: feature.detail, hidesMark: isHovering)
                    #if os(macOS)
                    // Inside the label, so the button scales with its card.
                    .overlay(alignment: .topTrailing) { playButton }
                    #endif
            }
        }
        // FeaturedCard already carries its own shared cached shadow.
        .buttonStyle(InteractiveCardStyle(showShadow: false))
        #if os(iOS)
        // On iOS a button inside another's label may lose its taps.
        .overlay(alignment: .topTrailing) { playButton }
        #endif
        .scrollAwareHover(perform: hover)
        .onDisappear {
            hoverExit?.cancel()
            isHovering = false
        }
        .contextMenu { Button("播放", systemImage: "play.fill", action: play) }
        .accessibilityAction(named: "播放", play)
    }

    /// Square cover with the title below it, like the official app's
    /// 甄选歌单 row; the tall card's caption line is dropped on phone.
    private var phoneCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            CachedAsyncImage(url: feature.coverURL)
                .frame(width: HomeLayout.phoneCoverSize, height: HomeLayout.phoneCoverSize)
                .clipShape(RoundedRectangle(cornerRadius: HomeLayout.phoneCoverCornerRadius,
                                            style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: HomeLayout.phoneCoverCornerRadius, style: .continuous)
                        .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
                )
                .overlay(alignment: .topLeading) {
                    if feature.playCount > 0 {
                        CompactPlayCountLabel(count: feature.playCount)
                            .padding(Theme.Spacing.small)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    PlatformMark(provider: feature.provider, size: 16)
                        .shadow(color: .black.opacity(0.35), radius: 3)
                        .padding(Theme.Spacing.small)
                }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.35), radius: 3)
                        .padding(Theme.Spacing.small)
                        .allowsHitTesting(false)
                }
            Text(feature.headline)
                .font(.app(size: 14))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .lineLimit(2, reservesSpace: true)
                .frame(width: HomeLayout.phoneCoverSize, alignment: .topLeading)
            if !feature.detail.isEmpty {
                Text(feature.detail)
                    .font(.app(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(width: HomeLayout.phoneCoverSize, alignment: .leading)
            }
        }
        .frame(width: HomeLayout.phoneCoverSize, height: 168, alignment: .topLeading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(feature.provider.name)，\(feature.headline)，\(feature.detail)")
    }

    @ViewBuilder
    private var playButton: some View {
        ZStack {
            if isHovering {
                FeaturedCardPlayButton(provider: feature.provider, visible: true, action: play)
                    .transition(.opacity.combined(with: .scale(scale: 0.7)))
            }
        }
        .animation(AppAnimation.spring, value: isHovering)
    }

    private func hover(_ hovering: Bool) {
        hoverExit?.cancel()
        #if os(iOS)
        // Pencil hovering ends as the tip touches down; the button must outlive
        // that tap instead of letting it fall through to the card.
        if !hovering {
            hoverExit = Task {
                try? await Task.sleep(nanoseconds: 400_000_000)
                if !Task.isCancelled { isHovering = false }
            }
            return
        }
        #endif
        isHovering = hovering
    }

    private func open() {
        if case .open(let destination) = feature.action { openDestination(destination) } else { play() }
    }

    private func play() {
        switch feature.action {
        case .fm(let provider): player.startFM(provider: provider)
        case .qqScene: player.startFM(provider: .qq, qqScene: .guessYouLike)
        case .qishuiScene: player.playQishuiScene(.defaultRecommendation)
        case .open:
            if !feature.tracks.isEmpty {
                player.play(tracks: feature.tracks, source: .none)
            } else if let id = feature.playlistID {
                player.play(context: .playlist(id: id, name: feature.headline))
            }
        }
    }
}

/// One section of one platform, as data. Internal (not private) so the
/// podcast page can render a single platform's shelves the same way.
struct AggregateSection: Identifiable, Equatable {
    enum Content: Equatable {
        case failure(title: String, message: String)
        case loading(title: String)
        case songs([Track], title: String, page: AggregatePage)
        case scenes([QishuiListeningScene], isLoading: Bool)
        case playlists([PlaylistSummary], slot: HomeDiscoverySlot)
        case albums([AlbumSummary])
        case artists([ArtistSummary])
    }

    let id: String
    let home: AggregateProviderHome
    let content: Content

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.home === rhs.home && lhs.content == rhs.content
    }

    /// Qishui's listening modes, every platform's songs, then playlists, then albums and artists.
    /// `featured` playlists already have a card in the first row.
    @MainActor
    static func all(in homes: [AggregateProviderHome], featured: Set<Int>) -> [AggregateSection] {
        let sections = homes.flatMap { modules(of: $0, featured: featured) }
        return (0...4).flatMap { group in sections.filter { $0.group == group } }
    }

    /// Sections of one kind are equally tall.
    var kind: String {
        switch content {
        case .failure: return "home-failure"
        case .loading, .songs: return "home-songs"
        case .scenes: return "home-scenes"
        case .playlists: return "home-playlists"
        case .albums: return "home-albums"
        case .artists: return "home-artists"
        }
    }

    func estimatedHeight(phone: Bool) -> CGFloat {
        guard phone else { return 260 }
        switch content {
        case .playlists, .albums: return 230
        default: return 260
        }
    }

    private var group: Int {
        switch content {
        case .scenes: return 0
        case .failure, .loading, .songs: return 1
        case .playlists: return 2
        case .albums: return 3
        case .artists: return 4
        }
    }

    @MainActor
    private static func modules(of home: AggregateProviderHome, featured: Set<Int>) -> [AggregateSection] {
        let discovery = home.discovery
        let songSlots = Set(home.songSlots)
        let shelves = Dictionary(home.playlistShelves(excluding: featured).map { ($0.slot, $0.playlists) },
                                 uniquingKeysWith: { first, _ in first })
        var result: [AggregateSection] = []
        // Daily songs live in their featured card; only a failure needs a row here.
        if home.daily.isEmpty, !home.isLoadingDaily, let error = home.dailyError {
            result.append(.init(id: "daily:\(home.id)", home: home,
                                content: .failure(title: home.dailyTitle, message: error)))
        }
        for module in home.provider.homeModules {
            let content: Content?
            switch module {
            case .similar:
                let tracks = home.suggestions.likedTracks
                content = tracks.isEmpty ? nil : .songs(tracks, title: String(localized: "根据你喜爱的歌曲推荐"),
                                                        page: .liked(home.provider))
            case .scenes:
                content = .scenes(home.scenes, isLoading: home.isLoadingScenes)
            case .albums:
                content = home.albums.isEmpty ? nil : .albums(home.albums)
            case .artists:
                content = home.artists.isEmpty ? nil : .artists(home.artists)
            case .discovery(let slot) where home.provider.showsSongRows(slot):
                if !songSlots.contains(slot) {
                    content = nil
                } else if case .songs(let tracks) = discovery.contents[slot], !tracks.isEmpty {
                    content = .songs(tracks, title: home.provider.homeTitle(for: slot), page: .discovery(home.provider, slot))
                } else {
                    content = discovery.loadingSlots.contains(slot) && discovery.isLoading ? .loading(title: home.provider.homeTitle(for: slot)) : nil
                }
            case .discovery(let slot):
                content = shelves[slot].map { .playlists($0, slot: slot) }
            }
            if let content { result.append(.init(id: "\(module.id):\(home.id)", home: home, content: content)) }
        }
        if !discovery.failedSlots.isEmpty, !discovery.isLoading, discovery.contents.isEmpty {
            result.append(.init(id: "failed:\(home.id)", home: home,
                                content: .failure(title: String(localized: "推荐"),
                                                  message: String(localized: "推荐加载失败，请重试"))))
        }
        return result
    }
}

struct AggregateSectionView: View, Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.section == rhs.section }

    let section: AggregateSection

    init(section: AggregateSection) {
        self.section = section
    }

    @Environment(\.openDestination) private var openDestination
    private var phoneLayout = PhonePageLayout()
    private var coverSize: CGFloat { phoneLayout.isEnabled ? HomeLayout.phoneCoverSize : HomeLayout.coverSize }
    private var coverCornerRadius: CGFloat {
        phoneLayout.isEnabled ? HomeLayout.phoneCoverCornerRadius : HomeLayout.coverCornerRadius
    }

    private var home: AggregateProviderHome { section.home }
    private var provider: MusicProvider { home.provider }

    var body: some View {
        // The container keeps every section exactly one row of the lazy stack.
        VStack(alignment: .leading, spacing: 0) {
            switch section.content {
            case .scenes(let scenes, let isLoading): sceneShelf(scenes, isLoading: isLoading)
            case .failure(let title, let message): failure(title, message: message)
            case .loading(let title): loading(title)
            case .songs(let tracks, let title, let page): songs(tracks, title: title, page: page)
            case .playlists(let playlists, let slot): playlistShelf(playlists, slot: slot)
            case .albums(let albums): albumShelf(albums)
            case .artists(let artists): artistShelf(artists)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func sceneShelf(_ scenes: [QishuiListeningScene], isLoading: Bool) -> some View {
        VStack(alignment: .leading, spacing: HomeLayout.headerSpacing) {
            AggregateSectionHeader(provider: provider, title: String(localized: "听歌模式"))
            QishuiScenesModule(scenes: scenes, isLoading: isLoading)
        }
    }

    private func playlistShelf(_ playlists: [PlaylistSummary], slot: HomeDiscoverySlot) -> some View {
        VStack(alignment: .leading, spacing: HomeLayout.headerSpacing) {
            AggregateSectionHeader(provider: provider, title: provider.homeTitle(for: slot)) {
                openDestination(.aggregate(.discovery(provider, slot)))
            }
            HomeCoverShelf(items: playlists, cardWidth: coverSize,
                           spacing: phoneLayout.isEnabled ? 10 : Theme.Spacing.component,
                           rows: phoneLayout.isEnabled ? 1 : 2) { playlist in
                NavigationLink(value: Destination.playlist(playlist.id)) {
                    PlaylistCoverCard(playlist: playlist,
                                      subtitle: slot == .radios ? playlist.copywriter ?? playlist.creator?.nickname : nil,
                                      size: coverSize, cornerRadius: coverCornerRadius,
                                      compact: phoneLayout.isEnabled)
                }
                .buttonStyle(.interactiveCard)
            }
        }
    }

    private func albumShelf(_ albums: [AlbumSummary]) -> some View {
        VStack(alignment: .leading, spacing: HomeLayout.headerSpacing) {
            AggregateSectionHeader(provider: provider, title: String(localized: "新碟上架")) {
                openDestination(.aggregate(.albums(provider)))
            }
            HomeCoverShelf(items: albums, cardWidth: coverSize,
                           spacing: phoneLayout.isEnabled ? 10 : Theme.Spacing.component,
                           rows: phoneLayout.isEnabled ? 1 : 2) { album in
                NavigationLink(value: Destination.album(album.id)) {
                    CoverCardBody(coverURL: album.picUrl?.resizedImageURL(384), title: album.name,
                                  subtitle: album.artistName, size: coverSize,
                                  cornerRadius: coverCornerRadius, reservesTitleSpace: true,
                                  compact: phoneLayout.isEnabled)
                }
                .buttonStyle(.interactiveCard)
            }
        }
    }

    private func artistShelf(_ artists: [ArtistSummary]) -> some View {
        VStack(alignment: .leading, spacing: HomeLayout.headerSpacing) {
            AggregateSectionHeader(provider: provider, title: String(localized: "推荐歌手")) {
                openDestination(.aggregate(.artists(provider)))
            }
            ProfileDetailCoverShelf(itemCount: artists.count, resetKey: artists.first?.id,
                                    artistCards: true) { visibleCount in
                ForEach(artists.prefix(visibleCount)) { artist in
                    NavigationLink(value: Destination.artist(artist.id)) {
                        ProfileDetailArtistCardBody(artist: artist)
                    }
                    .buttonStyle(.interactiveCard)
                }
            }
            .compatScrollClipDisabled()
        }
    }

    private func songs(_ tracks: [Track], title: String, page: AggregatePage) -> some View {
        VStack(alignment: .leading, spacing: HomeLayout.songHeaderSpacing) {
            AggregateSectionHeader(provider: provider, title: title) { openDestination(.aggregate(page)) }
            MusicTrackPanel(tracks: tracks, scrollsHorizontally: true,
                            horizontalRowLimit: 3, horizontalInset: Theme.Layout.trackListInset,
                            showsHorizontalPanel: false, showsRowSeparators: false)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func loading(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: HomeLayout.songHeaderSpacing) {
            AggregateSectionHeader(provider: provider, title: title)
            MusicLibraryLoadingView(rowsPerColumn: 3, scrollsHorizontally: true, showsHorizontalPanel: false,
                                    horizontalInset: Theme.Layout.trackListInset)
        }
    }

    private func failure(_ title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: HomeLayout.songHeaderSpacing) {
            AggregateSectionHeader(provider: provider, title: title)
            HStack(spacing: Theme.Spacing.control) {
                Text(message).foregroundStyle(.secondary).lineLimit(2)
                Button("重试") { Task { await home.load(force: true) } }
            }
            .font(Theme.Typography.secondary)
            .frame(maxWidth: .infinity, minHeight: 64)
            .padding(.horizontal, Theme.Layout.contentInset)
        }
    }
}

/// The platform's mark before the usual section header.
struct AggregateSectionHeader: View {
    let provider: MusicProvider
    let title: String
    var action: (() -> Void)?

    var body: some View {
        HStack(spacing: Theme.Spacing.small) {
            PlatformMark(provider: provider, size: 24)
            SectionHeader(title: LocalizedStringKey(title), action: action)
        }
        .frame(maxWidth: .infinity, minHeight: HomeLayout.songHeaderHeight, alignment: .leading)
        .padding(.horizontal, Theme.Layout.contentInset)
        .aboveHorizontalScroller()
    }
}

enum AggregatePage: Hashable {
    case daily(MusicProvider), liked(MusicProvider)
    case discovery(MusicProvider, HomeDiscoverySlot)
    case albums(MusicProvider), artists(MusicProvider)

    var provider: MusicProvider {
        switch self {
        case .daily(let provider), .liked(let provider), .discovery(let provider, _),
             .albums(let provider), .artists(let provider): return provider
        }
    }

    var title: String {
        switch self {
        case .daily(let provider): return AggregateProviderHome.dailyTitle(of: provider)
        case .liked: return String(localized: "根据你喜爱的歌曲推荐")
        case .discovery(let provider, let slot): return provider.homeTitle(for: slot)
        case .albums: return String(localized: "新碟上架")
        case .artists: return String(localized: "推荐歌手")
        }
    }
}

/// The full content of one section of the aggregated home page: songs as a
/// playlist page, anything else as a grid.
struct AggregatePageView: View {
    let page: AggregatePage
    @ObservedObject private var model = AggregateHomeModel.shared

    private var home: AggregateProviderHome? { model.home(of: page.provider) }

    private var songs: [Track]? {
        switch page {
        case .daily: return home?.daily ?? []
        case .liked: return home?.suggestions.likedTracks ?? []
        case .discovery(let provider, let slot):
            guard provider.showsSongRows(slot) else { return nil }
            if case .songs(let tracks) = home?.discovery.contents[slot] { return tracks }
            return []
        case .albums, .artists: return nil
        }
    }

    var body: some View {
        Group {
            if let songs {
                AggregateSongsPage(page: page, home: home, tracks: songs)
            } else {
                grid
            }
        }
        .panelRefresh(key: "aggregate-page:\(page):\(home?.id ?? "")") { force in
            model.sync()
            await home?.load(force: force)
        }
    }

    private var grid: some View {
        ScenePreservingScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.component) {
                HStack(spacing: Theme.Spacing.control) {
                    PlatformMark(provider: page.provider, size: 32)
                    Text(page.title).font(Theme.Typography.detailTitle).lineLimit(1)
                }
                CardGrid { cards }
                PlayerClearanceSpacer()
            }
            .padding(.horizontal, Theme.Layout.contentInset)
            .padding(.top, Theme.Layout.contentInset)
        }
        .navigationTitle(page.title)
    }

    @ViewBuilder
    private var cards: some View {
        switch page {
        case .albums:
            ForEach(home?.albums ?? []) { album in
                NavigationLink(value: Destination.album(album.id)) {
                    CoverCardBody(coverURL: album.picUrl?.resizedImageURL(384), title: album.name, subtitle: album.artistName)
                }
                .buttonStyle(.cardPress)
            }
        case .artists:
            ForEach(home?.artists ?? []) { artist in
                NavigationLink(value: Destination.artist(artist.id)) { ProfileDetailArtistCardBody(artist: artist) }
                    .buttonStyle(.cardPress)
            }
        case .discovery(_, let slot):
            ForEach(home?.playlists(in: slot) ?? []) { playlist in
                NavigationLink(value: Destination.playlist(playlist.id)) {
                    PlaylistCoverCard(playlist: playlist, subtitle: playlist.copywriter ?? playlist.creator?.nickname)
                }
                .buttonStyle(.cardPress)
            }
        case .daily, .liked:
            EmptyView()
        }
    }
}

/// A recommended song list, laid out exactly like a playlist.
private struct AggregateSongsPage: View {
    let page: AggregatePage
    let home: AggregateProviderHome?
    let tracks: [Track]
    @State private var filter = ""
    @State private var sort: MusicLibrarySort = .original
    @State private var searchFocused = false
    private let player = PlayerService.shared

    init(page: AggregatePage, home: AggregateProviderHome?, tracks: [Track]) {
        self.page = page
        self.home = home
        self.tracks = tracks
    }

    private var isDaily: Bool { if case .daily = page { return true } else { return false } }

    private var isLoading: Bool {
        guard tracks.isEmpty, let home else { return false }
        switch page {
        case .daily: return home.isLoadingDaily
        case .liked: return home.suggestions.isLoading
        default: return home.discovery.isLoading
        }
    }

    private var error: String? {
        switch page {
        case .daily: return home?.dailyError
        case .liked: return home?.suggestions.likedError
        case .discovery(_, let slot):
            return home?.discovery.failedSlots.contains(slot) == true ? String(localized: "推荐加载失败，请重试") : nil
        case .albums, .artists: return nil
        }
    }

    var body: some View {
        let displayed = sort.tracks(tracks, matching: filter)
        SongCollectionSplitPage {
            if isLoading {
                MusicLibraryHeaderSkeleton(showsSaveButton: false)
            } else {
                header(displayed)
            }
        } content: {
            if isLoading {
                MusicLibraryLoadingView()
            } else if tracks.isEmpty, let error {
                ErrorStateView(message: error) { Task { await home?.load(force: true) } }
                    .frame(minHeight: 300)
            } else if tracks.isEmpty {
                EmptyStateView(icon: "music.note.list", title: "暂无推荐歌曲").frame(minHeight: 300)
            } else if displayed.isEmpty {
                EmptyStateView(icon: "magnifyingglass", title: "没有匹配的歌曲",
                               subtitle: "试试其他歌名、歌手或专辑")
                    .frame(minHeight: 180)
            } else {
                MusicTrackPanel(
                    tracks: displayed,
                    showsLikeButton: true,
                    recommendationContext: isDaily && page.provider.supports(.recommendationFeedback) ? .daily : nil,
                    onRecommendationReduced: { home?.replaceDaily($0, with: $1) }
                )
            }
        }
        .loadingCrossfade(isLoading)
        .phoneCoverFlow(title: page.title, tracks: tracks, isLoading: isLoading && error == nil, cover: nil, source: .none, context: nil)
        .modifier(DetailArtworkBackground(artworkURL: tracks.first?.album.picUrl))
        .musicLibraryNavigationTitle(page.title, enabled: true)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        #endif
    }

    private func header(_ displayed: [Track]) -> some View {
        PlaylistHeader(
            artworkURL: tracks.first?.album.picUrl,
            title: page.title,
            subtitle: page.provider.name,
            avatarURL: nil,
            metadataText: [String(localized: "\(tracks.count) 首歌曲"), isDaily ? page.provider.descriptor.dailySongsRefreshNote : nil]
                .compactMap { $0 }.joined(separator: " · "),
            filter: $filter, searchFocused: $searchFocused,
            searchPlaceholder: String(localized: "在推荐中搜索")
        ) {
            PlaylistPrimaryActions(
                isSaved: false, canSave: false, canPlay: !displayed.isEmpty, isSaving: false,
                onToggleSaved: {},
                onPlayAll: { player.play(tracks: displayed, source: .none) },
                showsSaveButton: false
            ) {
                Menu {
                    Menu {
                        Picker("排序方式", selection: $sort) {
                            ForEach(MusicLibrarySort.allCases, id: \.self) { order in
                                Text(LocalizedStringKey(order.rawValue)).tag(order)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    } label: { Label("排序方式", systemImage: "arrow.up.arrow.down") }
                    DownloadCollectionButton(tracks: tracks, owner: "aggregate:\(page):\(SidebarResources.dailyPeriod())",
                                             name: page.title, enabled: !tracks.isEmpty, menuPresentation: true)
                } label: { PlaylistMoreLabel() }
                .accessibilityLabel("更多操作")
            }
        }
    }
}

/// NetEase-style phone home header: a search pill, the daily banner and a row
/// of red round entries. Every entry maps to an existing page or action;
/// entries the signed-in platforms do not support are omitted, not faked.
private struct NetEaseHomeHeader: View {
    let providers: [MusicProvider]
    let contentInset: CGFloat
    let open: (Destination) -> Void
    private let player = PlayerService.shared

    private var supportsDaily: Bool { providers.contains { $0.supports(.dailySongs) } }
    private var fmProvider: MusicProvider? { providers.first { $0.supports(.personalFM) } }
    private var supportsToplists: Bool { providers.contains { $0.supports(.toplists) } }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.component) {
            searchPill
            if supportsDaily { dailyBanner }
            entriesRow
        }
        .padding(.horizontal, contentInset)
        // Sits above the featured shelf: keep its taps on iOS 16.
        .aboveHorizontalScroller()
    }

    private var searchPill: some View {
        Button { open(.search("")) } label: {
            HStack(spacing: Theme.Spacing.small) {
                Image(systemName: "magnifyingglass")
                Text("搜索歌曲、歌手、歌单")
                Spacer(minLength: 0)
            }
            .font(Theme.Typography.secondary)
            .foregroundStyle(.secondary)
            .padding(.horizontal, Theme.Spacing.component)
            .frame(height: 40)
            .background(Color.primary.opacity(0.06), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("搜索")
    }

    private var dailyBanner: some View {
        Button { open(.daily) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text("每日推荐 · 专属歌单")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.white.opacity(0.85))
                Text("今日份的歌，点开就听")
                    .font(.app(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                Text("根据你的听歌喜好生成")
                    .font(Theme.Typography.secondary)
                    .foregroundStyle(.white.opacity(0.85))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Spacing.component)
            .background(
                LinearGradient(colors: [Color(red: 0.23, green: 0.25, blue: 0.35),
                                        Color(red: 0.48, green: 0.29, blue: 0.39),
                                        Color(red: 0.79, green: 0.44, blue: 0.35)],
                               startPoint: .leading, endPoint: .trailing),
                in: RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("每日推荐")
    }

    private var entriesRow: some View {
        HStack(alignment: .top, spacing: 0) {
            if supportsDaily {
                entry(title: "每日推荐", glyph: "\(Calendar.current.component(.day, from: Date()))") {
                    open(.daily)
                }
            }
            if let fmProvider {
                entry(title: "私人FM", systemImage: "radio") {
                    player.startFM(provider: fmProvider)
                }
            }
            if supportsToplists {
                entry(title: "排行榜", systemImage: "chart.bar") { open(.toplists) }
            }
            entry(title: "收藏", systemImage: "heart.fill") { open(.collections) }
            entry(title: "听歌报告", systemImage: "chart.pie") { open(.listeningReport) }
        }
    }

    private func entry(title: String, glyph: String? = nil, systemImage: String? = nil,
                       action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(Theme.accent)
                    if let glyph {
                        Text(glyph)
                            .font(.app(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                    } else if let systemImage {
                        Image(systemName: systemImage)
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 48, height: 48)
                Text(title)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}
