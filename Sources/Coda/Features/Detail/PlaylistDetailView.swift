import SwiftUI

struct PlaylistSearchActionKey: LayoutValueKey {
    static let defaultValue = false
}

/// Fill one horizontal bar. Text controls share the available width while
/// icon-only actions retain a compact hit target; search participates in the row.
struct PlaylistActionLayout: Layout {
    var spacing: CGFloat

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        guard !subviews.isEmpty else { return [] }
        let gap = min(spacing, width / CGFloat(max(1, subviews.count * 4)))
        let icons = subviews.map { !$0[PlaylistSearchActionKey.self] && $0.sizeThatFits(.unspecified).width <= 44 }
        let iconCount = icons.filter { $0 }.count
        let flexibleCount = subviews.count - iconCount
        let usable = max(0, width - gap * CGFloat(subviews.count - 1))
        let iconWidth = min(44, usable / CGFloat(subviews.count))
        let flexibleWidth = flexibleCount > 0
            ? max(0, usable - CGFloat(iconCount) * iconWidth) / CGFloat(flexibleCount) : iconWidth
        var x: CGFloat = 0
        return icons.map { icon in
            let itemWidth = icon ? iconWidth : flexibleWidth
            defer { x += itemWidth + gap }
            return CGRect(x: x, y: 0, width: itemWidth, height: 44)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let idealWidth = subviews.reduce(CGFloat.zero) { $0 + $1.sizeThatFits(.unspecified).width }
            + spacing * CGFloat(max(0, subviews.count - 1))
        return CGSize(width: max(1, proposal.width ?? idealWidth), height: subviews.isEmpty ? 0 : 44)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            view.place(at: CGPoint(x: bounds.minX + frame.midX, y: bounds.minY + frame.midY),
                       anchor: .center, proposal: ProposedViewSize(frame.size))
        }
    }
}


struct PlaylistDetailView: View {
    let playlistID: Int
    var isLikedList = false
    var recommendationContext: RecommendationContext?
    var onDeleted: (() -> Void)?

    @State private var refreshGate = PanelRefreshGate()
    @StateObject private var model: PlaylistContent
    @ObservedObject private var downloads = DownloadManager.shared
    // This page only sends playback commands; individual rows observe playback.
    private let player = PlayerService.shared
    @EnvironmentObject private var account: AccountStore
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var colorScheme
    @State private var showFullDescription = false
    @State private var isSubscribing = false
    @State private var isDeleting = false
    @State private var confirmDelete = false
    @State private var showRename = false
    @State private var isRenaming = false
    @State private var playlistName = ""
    @Environment(\.dismiss) private var dismiss
    @State private var searchFocused = false
    #if os(iOS)
    @State private var showSearch = false
    #endif

    init(playlistID: Int, isLikedList: Bool = false, recommendationContext: RecommendationContext? = nil, onDeleted: (() -> Void)? = nil) {
        self.playlistID = playlistID
        self.isLikedList = isLikedList
        self.recommendationContext = recommendationContext
        self.onDeleted = onDeleted
        _model = StateObject(wrappedValue: PlaylistContent(playlistID: playlistID))
    }

    /// Account metadata is already available when the sidebar opens liked songs.
    /// Keep its real header mounted while the async snapshot/network load fills
    /// in the tracks, rather than swapping a skeleton for a different hierarchy.
    private var displayedDetail: PlaylistDetail? {
        if model.loadedScope == account.offlineScope, var detail = model.detail {
            // A renamed playlist shows its new name before the detail reloads.
            if let summary = account.createdPlaylists(on: provider).first(where: { $0.id == playlistID }) {
                detail.name = summary.name
            }
            return detail
        }
        guard account.authenticatedAccountID != nil,
              let summary = account.userPlaylists.first(where: { $0.id == playlistID }),
              isLikedList || summary.isLikedSongsList else { return nil }
        return PlaylistDetail(summary: summary)
    }

    private var isOwnPlaylist: Bool {
        guard provider == account.provider else {
            return AggregateMode.shared.owns(creatorID: displayedDetail?.creator?.userId, on: provider)
        }
        guard let userID = account.profile?.userId else { return false }
        return displayedDetail?.creator?.userId == userID
    }

    /// The platform this playlist belongs to.
    private var provider: MusicProvider { account.provider(for: playlistID) }

    private var isLikedPlaylist: Bool {
        isLikedList || (displayedDetail?.specialType == 5 && isOwnPlaylist)
    }

    private var isCompact: Bool { phoneLayout.isEnabled }
    private var isOffline: Bool { downloads.network.isKnown && !downloads.network.connected }

    var phoneLayout = PhonePageLayout()
    private var usesPhoneHeader: Bool { phoneLayout.isEnabled }

    private var supportsPlaylistSearch: Bool {
        #if os(iOS)
        return true
        #else
        return false
        #endif
    }

    private var isSearchActive: Bool {
        #if os(iOS)
        return supportsPlaylistSearch && showSearch
        #else
        return false
        #endif
    }

    var body: some View {
        ScrollViewReader { proxy in
            onlineContent
                .panelRefresh(key: "playlist:\(playlistID):\(account.libraryRevision):\(downloads.network.isKnown):\(downloads.network.connected)") {
                    await loadPlaylist(force: $0)
                }

        }
        .phoneCoverFlow(title: displayedDetail?.name ?? "", tracks: model.loadedScope == account.offlineScope ? playable : [],
                        isLoading: model.isLoading, cover: displayedDetail?.coverURL, source: displayedDetail?.playSource ?? .playlist(playlistID),
                        context: displayedDetail.map { .playlist(id: playlistID, name: $0.name) })
        .confirmationDialog("删除歌单？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除歌单", role: .destructive) { deletePlaylist() }
            Button("取消", role: .cancel) {}
        } message: { Text("歌单将从当前音乐账户中删除。") }
        .alert("重命名歌单", isPresented: $showRename) {
            TextField("歌单名称", text: $playlistName)
            Button("保存") { renamePlaylist() }
            Button("取消", role: .cancel) {}
        }
    }

    private func renamePlaylist() {
        guard !isRenaming, !isDeleting, isOwnPlaylist, !isLikedPlaylist else { return }
        let name = playlistName
        isRenaming = true
        Task {
            defer { isRenaming = false }
            do {
                let verified = try await MusicProviderContext.scope(provider) {
                    try await PlatformCatalogStore.shared.renamePlaylist(id: playlistID, name: name)
                }
                model.detail?.name = verified
                ToastCenter.shared.show("歌单已重命名")
            } catch { ToastCenter.shared.show(error.localizedDescription) }
        }
    }

    private func deletePlaylist() {
        guard !isDeleting, isOwnPlaylist, !isLikedPlaylist else { return }
        isDeleting = true
        Task {
            defer { isDeleting = false }
            do {
                try await MusicLibrary.deletePlaylist(id: playlistID)
                await account.refreshLibrary()
                ToastCenter.shared.show("歌单已删除")
                if let onDeleted { onDeleted() } else { dismiss() }
            } catch { ToastCenter.shared.show("删除失败：\(error.localizedDescription)") }
        }
    }

    private func loadPlaylist(force: Bool = true) async {
        let key = "\(playlistID):\(account.offlineScope ?? "pending"):\(account.libraryRevision):\(isOffline)"
        guard let ticket = refreshGate.begin(key: key, lifetime: 300, force: force) else { return }
        let allowNetwork = !isOffline
        await model.load(allowNetwork: allowNetwork,
                         summary: account.userPlaylists.first { $0.id == playlistID })
        refreshGate.finish(ticket, success: allowNetwork && model.errorMessage == nil && model.detail != nil)
    }

    @ViewBuilder
    private var onlineContent: some View {
        Group {
            if let detail = displayedDetail {
                let filteredTracks = model.loadedScope == account.offlineScope ? model.filteredTracks : []
                let hasSearchQuery = !model.filter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if isCompact {
                    phonePage(detail, filteredTracks: filteredTracks, hasSearchQuery: hasSearchQuery)
                } else {
                    SongCollectionSplitPage {
                        collectionHeader(detail)
                    } content: {
                        tracksContent(detail, filteredTracks: filteredTracks, hasSearchQuery: hasSearchQuery)
                    }
                }
            } else if model.isLoading {
                SongCollectionSplitPage {
                    loadingHeader
                } content: {
                    MusicLibraryLoadingView()
                }
            } else {
                ScenePreservingScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                        if isOffline {
                            EmptyStateView(icon: "music.note.list", title: "联网后载入歌曲")
                                .frame(minHeight: 400)
                        } else {
                            ErrorStateView(message: model.errorMessage ?? String(localized: "无法加载歌单，请重试")) {
                                Task { await loadPlaylist() }
                            }
                            .frame(minHeight: 400)
                        }
                        PlayerClearanceSpacer()
                    }
                }
            }
        }
        .id("playlistTop")
        .loadingCrossfade(model.isLoading)
        .modifier(DetailArtworkBackground(artworkURL: displayedDetail?.coverURL))
        .musicLibraryNavigationTitle(displayedDetail?.name ?? String(localized: "歌单"), enabled: true)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            if isCompact, let detail = displayedDetail {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        withAnimation(AppAnimation.standard) { showSearch.toggle() }
                        if showSearch { searchFocused = true }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("在歌单中搜索")
                    playlistMoreMenu(detail, plainLabel: true)
                }
            }
        }
        #endif
    }

    // MARK: - NetEase phone playlist page

    /// Dark artwork header (cover left, title/creator right, share/简介/收藏
    /// capsules) over a white sheet with 播放全部 and the track rows, like
    /// the official app. No playlist-comments page exists in Coda, so no
    /// 评论 capsule is faked.
    private func phonePage(_ detail: PlaylistDetail, filteredTracks: [Track],
                           hasSearchQuery: Bool) -> some View {
        ScenePreservingScrollView {
            VStack(spacing: 0) {
                phoneHeader(detail)
                VStack(spacing: 0) {
                    playAllRow(detail)
                    #if os(iOS)
                    if isSearchActive {
                        HStack(spacing: Theme.Spacing.tight) {
                            PlaylistSearchField(text: $model.filter, isFocused: $searchFocused)
                            Button("取消") {
                                model.filter = ""
                                searchFocused = false
                                withAnimation(AppAnimation.standard) { showSearch = false }
                            }
                            .buttonStyle(.plain)
                            .padding(.trailing, Theme.Spacing.small)
                        }
                        .frame(height: 52)
                        .padding(.horizontal, 8)
                        .transition(.opacity)
                    }
                    #else
                    PlaylistSearchBar(text: $model.filter, isFocused: $searchFocused)
                        .padding(.horizontal, Theme.Layout.contentInset)
                        .padding(.bottom, Theme.Spacing.small)
                    #endif
                    tracksContent(detail, filteredTracks: filteredTracks, hasSearchQuery: hasSearchQuery)
                    PlayerClearanceSpacer()
                }
                .background(Platform.windowBackgroundColor,
                            in: UnevenRoundedRectangle(topLeadingRadius: 16, topTrailingRadius: 16,
                                                       style: .continuous))
                .padding(.top, -16)
            }
        }
    }

    private func phoneHeader(_ detail: PlaylistDetail) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                CachedAsyncImage(url: detail.coverURL?.resizedImageURL(512), animated: false) {
                    Theme.LikedMusic.cover
                }
                .frame(width: 110, height: 110)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 10) {
                    Text(isLikedPlaylist ? String(localized: "我喜欢的音乐") : detail.name)
                        .font(.app(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .accessibilityAddTraits(.isHeader)
                        .appMainTitle()
                    HStack(spacing: 6) {
                        if let avatar = detail.creator?.avatarUrl {
                            CachedAsyncImage(url: avatar.resizedImageURL(80), animated: false) {
                                Image(systemName: "person.crop.circle.fill")
                                    .resizable()
                                    .foregroundStyle(.white.opacity(0.7))
                            }
                            .frame(width: 20, height: 20)
                            .clipShape(Circle())
                            .accessibilityHidden(true)
                        }
                        Text(detail.creator?.nickname ?? provider.name)
                            .lineLimit(1)
                        if detail.playCount > 0 {
                            Text("|")
                                .foregroundStyle(.white.opacity(0.55))
                            Text("\(Formatters.playCount(detail.playCount))次播放")
                                .lineLimit(1)
                        }
                    }
                    .font(.app(size: 13))
                    .foregroundStyle(.white.opacity(0.88))
                }
                .padding(.top, 4)
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                if let shareURL = playlistShareURL(detail) {
                    ShareLink(item: shareURL) {
                        phoneCapsuleLabel(title: "分享", icon: "arrowshape.turn.up.right")
                    }
                    .buttonStyle(.plain)
                }
                if let description = detail.description, !description.isEmpty {
                    Button { showFullDescription = true } label: {
                        phoneCapsuleLabel(title: "简介", icon: "text.alignleft")
                    }
                    .buttonStyle(.plain)
                }
                Button { toggleSubscribe(detail) } label: {
                    phoneCapsuleLabel(title: detail.subscribed || isOwnPlaylist ? "已收藏" : "收藏",
                                      icon: detail.subscribed || isOwnPlaylist
                                          ? "checkmark" : "folder.badge.plus")
                }
                .buttonStyle(.plain)
                .disabled(!canSubscribe(detail) || isSubscribing)
                .opacity(canSubscribe(detail) ? 1 : 0.55)
                .accessibilityIdentifier("playlistSubscribe")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        // The white sheet overlaps the header's foot.
        .padding(.bottom, 34)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            // Darken the artwork backdrop so white text stays readable on
            // light covers; the backdrop itself is DetailArtworkBackground.
            LinearGradient(colors: [.black.opacity(0.22), .black.opacity(0.42)],
                           startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea(edges: .top)
        }
        .sheet(isPresented: $showFullDescription) {
            ScenePreservingScrollView {
                Text(detail.description ?? "")
                    .padding(Theme.Spacing.page)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            #if os(iOS)
            .presentationDetents([.medium, .large])
            #endif
        }
    }

    private func phoneCapsuleLabel(title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
            Text(title)
                .font(.app(size: 15))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 44)
        .compatGlass(interactive: true, in: Capsule())
        .contentShape(Capsule())
    }

    /// Only NetEase playlist ids have a known public page; other platforms
    /// get no share capsule rather than a wrong link.
    private func playlistShareURL(_ detail: PlaylistDetail) -> URL? {
        guard provider == .netease else { return nil }
        return URL(string: "https://music.163.com/#/playlist?id=\(detail.id)")
    }

    private func playAllRow(_ detail: PlaylistDetail) -> some View {
        HStack(spacing: 12) {
            Button {
                player.play(tracks: playable, source: detail.playSource,
                            context: .playlist(id: playlistID, name: detail.name))
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Color(red: 0.925, green: 0.255, blue: 0.255), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("播放全部")
                            .font(.app(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text(playAllSubtitle(detail))
                            .font(.app(size: 13))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
            .disabled(playable.isEmpty)
            .opacity(playable.isEmpty ? 0.45 : 1)
            Spacer(minLength: 0)
            Menu {
                Picker("排序方式", selection: $model.sortOrder) {
                    ForEach(PlaylistTrackSort.allCases, id: \.self) { order in
                        Text(LocalizedStringKey(order.rawValue)).tag(order)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            #if os(macOS)
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            #endif
            .accessibilityLabel("排序方式")
            DownloadCollectionButton(tracks: model.tracks, owner: "playlist:\(playlistID)",
                                     name: detail.name, enabled: model.canDownloadAll, compact: true)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 6)
        .aboveHorizontalScroller()
    }

    private func playAllSubtitle(_ detail: PlaylistDetail) -> String {
        let count = detail.trackCount > 0 ? detail.trackCount : model.tracks.count
        let total = model.tracks.reduce(0.0) { $0 + $1.duration }
        guard total > 0 else { return String(localized: "\(count)首") }
        let minutes = Int(total / 60)
        let duration = minutes >= 60
            ? (minutes % 60 == 0
                ? String(localized: "\(minutes / 60)小时")
                : String(localized: "\(minutes / 60)小时\(minutes % 60)分"))
            : String(localized: "\(max(minutes, 1))分钟")
        return String(localized: "\(count)首 · \(duration)")
    }

    @ViewBuilder
    private func tracksContent(_ detail: PlaylistDetail, filteredTracks: [Track],
                               hasSearchQuery: Bool) -> some View {
        #if os(iOS)
        if supportsPlaylistSearch && hasSearchQuery && !isCompact {
            HStack {
                Text("找到 \(filteredTracks.count) 首匹配歌曲")
                if !isSearchActive {
                    Spacer()
                    Button("清空搜索") { model.filter = "" }
                }
            }
            .font(Theme.Typography.secondary)
            .foregroundStyle(.secondary)
            .padding(.horizontal, Theme.Layout.contentInset)
            .padding(.top, isCompact ? 0 : Theme.Spacing.component)
        }
        #endif

        if hasSearchQuery && filteredTracks.isEmpty && !model.isLoading && !model.isLoadingMore && model.errorMessage == nil {
            EmptyStateView(icon: "magnifyingglass", title: "没有匹配的歌曲",
                           subtitle: "试试其他歌名、歌手或专辑")
                .frame(minHeight: 180)
        }

        if !filteredTracks.isEmpty {
            MusicTrackPanel(
                tracks: filteredTracks,
                source: detail.playSource,
                context: .playlist(id: playlistID, name: detail.name),
                playbackQueue: playable,
                showsLikeButton: !isLikedPlaylist,
                showsDuration: !isCompact,
                showsMoreButton: isCompact,
                removableFromPlaylistID: isOwnPlaylist ? playlistID : nil,
                onRemoved: { track in Task { await model.remove(track) } },
                recommendationContext: recommendationContext,
                onRecommendationReduced: { model.replaceRecommendation($0, with: $1) }
            )
        }

        playlistStatus(detail)
    }

    @ViewBuilder
    private func playlistStatus(_ detail: PlaylistDetail) -> some View {
        if model.isLoading || model.isLoadingMore {
            MusicLibraryLoadingView(rowsPerColumn: model.tracks.isEmpty ? 6 : 2)
        } else if model.tracks.isEmpty {
            if let message = model.errorMessage {
                ErrorStateView(message: message) { Task { await loadPlaylist() } }
            } else if detail.trackCount > 0, !isOffline {
                ErrorStateView(message: String(localized: "歌单数据不完整，请重试")) { Task { await loadPlaylist() } }
            } else {
                Text(detail.trackCount == 0 ? String(localized: "歌单暂无歌曲") : String(localized: "联网后载入歌曲"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.Spacing.largeSection)
            }
        } else if model.tracks.count < detail.trackCount {
            Text("已载入 \(model.tracks.count)/\(detail.trackCount) 首")
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, Theme.Layout.contentInset)
        }

        if !model.tracks.isEmpty {
            PanelRefreshFailure(message: model.errorMessage) { Task { await loadPlaylist() } }
                .padding(.horizontal, Theme.Layout.contentInset)
        }
    }

    private func collectionHeader(_ detail: PlaylistDetail) -> some View {
        PlaylistHeader(
            artworkURL: detail.coverURL,
            title: detail.name,
            subtitle: detail.creator?.nickname ?? provider.name,
            avatarURL: detail.creator?.avatarUrl,
            metadataText: detail.playCount > 0
                ? String(localized: "\(detail.trackCount) 首歌曲 · \(Formatters.playCount(detail.playCount)) 次播放")
                : String(localized: "\(detail.trackCount) 首歌曲"),
            filter: $model.filter, searchFocused: $searchFocused
        ) {
            detailActions(detail)
        }
    }

    private func detailActions(_ detail: PlaylistDetail, horizontalPadding: CGFloat? = nil) -> some View {
        PlaylistPrimaryActions(
            isSaved: detail.subscribed || isOwnPlaylist,
            canSave: canSubscribe(detail),
            canPlay: !playable.isEmpty,
            isSaving: isSubscribing,
            onToggleSaved: { toggleSubscribe(detail) },
            onPlayAll: {
                player.play(tracks: playable, source: detail.playSource,
                            context: .playlist(id: playlistID, name: detail.name))
            },
            horizontalPadding: horizontalPadding
        ) {
            playlistMoreMenu(detail)
        }
    }
    private func playlistMoreMenu(_ detail: PlaylistDetail, plainLabel: Bool = false) -> some View {
        Menu {
                if let description = detail.description, !description.isEmpty {
                    Button { showFullDescription = true } label: {
                        Label("歌单简介", systemImage: "text.alignleft")
                    }
                }
                if isLikedPlaylist, provider.supports(.intelligenceList) {
                    Button(action: startHeartbeat) { Label("心动", systemImage: "waveform.path.ecg") }
                        .disabled(playable.isEmpty)
                }
            if isOwnPlaylist, !isLikedPlaylist, provider.supportsPlaylistRename {
                Button("重命名歌单") {
                    playlistName = detail.name
                    showRename = true
                }
                .disabled(isRenaming || isDeleting)
            }
            if isOwnPlaylist, !isLikedPlaylist, provider.supports(.playlistDeletion) {
                Button("删除歌单", role: .destructive) { confirmDelete = true }
                    .disabled(isDeleting)
            }
            Menu {
                Picker("排序方式", selection: $model.sortOrder) {
                    ForEach(PlaylistTrackSort.allCases, id: \.self) { order in
                        Text(LocalizedStringKey(order.rawValue)).tag(order)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: { Label("排序方式", systemImage: "arrow.up.arrow.down") }
            DownloadCollectionButton(tracks: model.tracks, owner: "playlist:\(playlistID)", name: detail.name,
                                     enabled: model.canDownloadAll, menuPresentation: true)
        } label: {
            if plainLabel {
                Image(systemName: "ellipsis")
                    .rotationEffect(.degrees(90))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            } else {
                PlaylistMoreLabel()
            }
        }
        .sheet(isPresented: Binding(get: { showFullDescription && !plainLabel },
                                    set: { if !$0 { showFullDescription = false } })) {
            ScenePreservingScrollView {
                Text(detail.description ?? "")
                    .padding(Theme.Spacing.page)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            #if os(iOS)
            .presentationDetents([.medium, .large])
            #endif
        }
        .accessibilityLabel("更多操作")
        .accessibilityIdentifier("playlistMoreActions")
    }

    /// Gray tracks resolve from other sources, so every track is playable.
    private var playable: [Track] { model.orderedTracks }

    private func startHeartbeat() {
        Task {
            guard let seed = playable.randomElement() else { return }
            do {
                let tracks = try await MusicLibrary.intelligenceList(songID: seed.id, playlistID: playlistID)
                guard !tracks.isEmpty else {
                    ToastCenter.shared.show(String(localized: "心动模式暂时不可用"))
                    return
                }
                player.play(tracks: tracks, source: .playlist(playlistID), context: .heartbeat)
                ToastCenter.shared.show(String(localized: "已开启心动模式"))
            } catch {
                ToastCenter.shared.show(error.localizedDescription)
            }
        }
    }

    private func canSubscribe(_ detail: PlaylistDetail) -> Bool {
        provider.supports(.playlistSubscriptions) && account.isLoggedIn(on: provider) && !isOwnPlaylist &&
            (provider.platform as? any PlatformPlaylistSubscriptions)?.canSubscribe(to: detail) != false
    }

    private func toggleSubscribe(_ detail: PlaylistDetail) {
        guard !isSubscribing, canSubscribe(detail) else { return }
        let binding = MusicProviderContext.shared.authenticationKey
        let target = !detail.subscribed
        isSubscribing = true
        Task {
            defer { isSubscribing = false }
            do {
                try await MusicLibrary.subscribePlaylist(id: detail.id, subscribe: target)
                guard binding == MusicProviderContext.shared.authenticationKey else { return }
                model.detail?.subscribed = target
                await account.refreshLibrary()
            } catch {
                guard binding == MusicProviderContext.shared.authenticationKey else { return }
                ToastCenter.shared.show(error.localizedDescription)
            }
        }
    }

    private var loadingHeader: some View {
        MusicLibraryHeaderSkeleton()
    }
}
