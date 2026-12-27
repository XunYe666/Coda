import SwiftUI

/// Which full-screen player presentation the user picked in Settings.
/// Stored as its raw value under `player.interfaceStyle`; original is the
/// default so existing installs see no change.
enum PlayerInterfaceStyle: String, CaseIterable, Identifiable {
    case original
    case netease

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return String(localized: "原版")
        case .netease: return String(localized: "网易云")
        }
    }

    var detail: String {
        switch self {
        case .original: return String(localized: "大封面与逐字歌词")
        case .netease: return String(localized: "黑胶唱片与唱臂")
        }
    }

    static let storageKey = "player.interfaceStyle"
}

#if os(iOS)
/// NetEase-style player, laid out like the official app: mode label up
/// top, big spinning vinyl with a bent tonearm, title/artist with the
/// heart and comment buttons under the disc, thin white scrubber, plain
/// transport glyphs and a small icon row at the bottom. Tap the disc for
/// full lyrics. Playback, lyrics, queue, comments and favorites all
/// reuse the original player's parts; counts the platform does not
/// report (likes/comments) are not invented.
struct NetEaseNowPlayingView: View {
    let onOpenDestination: (Destination) -> Void
    let onClose: () -> Void

    @EnvironmentObject private var player: PlayerService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showsLyrics = false
    @State private var showsQueue = false
    @State private var comments: SongCommentsStore?
    @State private var showAddToPlaylist = false
    /// Vinyl rotation: degrees banked while paused plus the current run.
    @State private var rotationBase: Double = 0
    @State private var rotationStart: Date?

    private var track: Track? { player.currentTrack }
    private var artworkURL: URL? { track?.album.picUrl?.resizedImageURL(1024) }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                backdrop(size: geo.size)
                VStack(spacing: 0) {
                    middle(width: geo.size.width)
                        .frame(maxHeight: .infinity)
                    if showsLyrics {
                        lyricsActionRow
                    } else {
                        titleRow
                    }
                    NowPlayingScrubber(trackHeight: 2, tint: .white)
                        .padding(.horizontal, 24)
                        // Only the scrubber sits higher; the rows around
                        // it keep their places.
                        .offset(y: -14)
                    transportRow
                    bottomRow
                }
                // Clear the status bar + dismiss handle at the top and the
                // home indicator at the bottom; the backdrop itself runs
                // edge to edge (see ignoresSafeArea below).
                .padding(.top, geo.safeAreaInsets.top + 12)
                .padding(.bottom, geo.safeAreaInsets.bottom + 38)
            }
            // Pin to the screen size: an intrinsically-wide backdrop image
            // otherwise stretches the ZStack and pushes every control
            // off the right edge (same guard as the original player).
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        // The cover's background is clear, so anything this page does not
        // paint shows the tab bar/mini player underneath. Paint the whole
        // screen: without this the geometry stops at the safe area (plus
        // the tab accessory inset) and the transport row lands on top of
        // the tab bar.
        .ignoresSafeArea()
        .foregroundStyle(.white)
        .onAppear {
            if player.isPlaying, rotationStart == nil { rotationStart = Date() }
        }
        .onChange(of: player.isPlaying) { playing in
            if playing {
                if rotationStart == nil { rotationStart = Date() }
            } else {
                rotationBase = rotationAngle(at: Date())
                rotationStart = nil
            }
        }
        .onChange(of: player.currentTrack?.id) { _ in
            comments = nil
            showAddToPlaylist = false
        }
        .sheet(isPresented: $showsQueue) {
            IOSInlinePlaybackQueueView()
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Color(red: 0.13, green: 0.13, blue: 0.15))
                .foregroundStyle(.white)
                .environment(\.colorScheme, .dark)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: Binding(
            get: { comments != nil },
            set: { if !$0 { comments = nil } }
        )) {
            if let track, let comments {
                SongCommentsColumn(track: track, model: comments)
                    .padding(.horizontal, 20)
                    .padding(.top, 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(Color(red: 0.13, green: 0.13, blue: 0.15))
                    .foregroundStyle(.white)
                    .environment(\.colorScheme, .dark)
                    .presentationDetents([.medium, .large])
            }
        }
        .sheet(isPresented: $showAddToPlaylist) {
            if let track { AddToPlaylistSheet(track: track) }
        }
    }

    // MARK: - Backdrop

    private func backdrop(size: CGSize) -> some View {
        ZStack {
            Color(red: 0.16, green: 0.15, blue: 0.18)
            CachedAsyncImage(url: artworkURL, animated: false) {
                Color.clear
            }
            // Explicit frame: without it the fill image reports its full
            // pixel size as ideal size and stretches the whole page.
            .frame(width: size.width, height: size.height)
            .clipped()
            .blur(radius: 60)
            .opacity(0.65)
            Color.black.opacity(0.58)
        }
        .frame(width: size.width, height: size.height)
        .ignoresSafeArea()
        .clipped()
        .accessibilityHidden(true)
    }

    // MARK: - Top bar

    // MARK: - Disc / lyrics

    @ViewBuilder
    private func middle(width: CGFloat) -> some View {
        if showsLyrics {
            ZStack(alignment: .bottomTrailing) {
                if let lyrics = player.lyrics, !lyrics.isEmpty {
                    NetEaseLyricsColumn(lyrics: lyrics)
                        .id(player.currentTrack?.id)
                } else {
                    Text(player.lyrics?.isInstrumental == true ? "纯音乐，请欣赏" : "暂无歌词")
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) { showsLyrics = false }
                } label: {
                    Image(systemName: "opticaldisc")
                        .font(.system(size: 20))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(.white.opacity(0.14)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("回到唱片")
                .padding(.trailing, 16)
                .padding(.bottom, 8)
            }
            .padding(.horizontal, 12)
        } else {
            disc(width: width)
        }
    }

    private func disc(width: CGFloat) -> some View {
        let size = min(max(width - 76, 232), 328)
        return ZStack(alignment: .topTrailing) {
            Button {
                withAnimation(.easeInOut(duration: 0.25)) { showsLyrics = true }
            } label: {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0,
                                        paused: !player.isPlaying || reduceMotion)) { context in
                    vinyl(size: size)
                        .rotationEffect(.degrees(reduceMotion ? 0 : rotationAngle(at: context.date)))
                }
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("黑胶唱片")
            .accessibilityHint("点按切换到歌词")

            tonearm(discSize: size)
                .allowsHitTesting(false)
        }
        .frame(width: size, height: size)
        .frame(maxWidth: .infinity)
        .padding(.top, 54)
    }

    private func vinyl(size: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(Color(red: 0.07, green: 0.07, blue: 0.08))
                .overlay(Circle().stroke(.white.opacity(0.10), lineWidth: 6))
                .shadow(color: .black.opacity(0.5), radius: 24, y: 14)
            ForEach([0.95, 0.90, 0.85, 0.80, 0.75], id: \.self) { fraction in
                Circle()
                    .stroke(.white.opacity(0.05), lineWidth: 1.5)
                    .frame(width: size * fraction, height: size * fraction)
            }
            CachedAsyncImage(url: artworkURL, animated: false) {
                ZStack {
                    Color.white.opacity(0.08)
                    Image(systemName: "music.note")
                        .foregroundStyle(.white.opacity(0.4))
                }
            }
            .frame(width: size * 0.68, height: size * 0.68)
            .clipShape(Circle())
            Circle()
                .fill(.white.opacity(0.9))
                .frame(width: 14, height: 14)
        }
        .frame(width: size, height: size)
    }

    /// Bent tonearm like the official app: the pivot sits above the disc
    /// right of centre, the arm curves down to a cartridge at the disc's
    /// top-right edge. Playing, the cartridge rests on the grooves;
    /// paused, the whole arm swings right and lifts off the disc.
    private func tonearm(discSize: CGFloat) -> some View {
        // Local canvas; the pivot is the rotation anchor.
        let pivot = CGPoint(x: 62, y: 26)
        return ZStack {
            Path { path in
                path.move(to: pivot)
                path.addCurve(to: CGPoint(x: 138, y: 96),
                              control1: CGPoint(x: 92, y: 58),
                              control2: CGPoint(x: 104, y: 78))
                path.addLine(to: CGPoint(x: 166, y: 104))
            }
            .stroke(Color(red: 0.92, green: 0.92, blue: 0.94),
                    style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            .shadow(color: .black.opacity(0.35), radius: 3, y: 2)

            // Cartridge at the arm's end.
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color(red: 0.92, green: 0.92, blue: 0.94))
                .frame(width: 36, height: 17)
                .overlay(alignment: .trailing) {
                    HStack(spacing: 2) {
                        ForEach(0..<3, id: \.self) { _ in
                            Rectangle().fill(.black.opacity(0.35)).frame(width: 1.5, height: 9)
                        }
                    }
                    .padding(.trailing, 4)
                }
                .rotationEffect(.degrees(14))
                .position(x: 176, y: 108)

            // Pivot: dark seat, white cap, grey centre.
            Circle().fill(.black.opacity(0.35)).frame(width: 36, height: 36)
                .position(pivot)
            Circle().fill(Color(red: 0.93, green: 0.93, blue: 0.95)).frame(width: 24, height: 24)
                .position(pivot)
            Circle().fill(Color(red: 0.62, green: 0.62, blue: 0.66)).frame(width: 9, height: 9)
                .position(pivot)
        }
        .frame(width: 200, height: 130)
        .rotationEffect(.degrees(player.isPlaying ? 42 : 0),
                        anchor: UnitPoint(x: pivot.x / 200, y: pivot.y / 130))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.55), value: player.isPlaying)
        .offset(x: discSize * 0.10, y: -104)
    }

    private func rotationAngle(at date: Date) -> Double {
        guard let rotationStart else { return rotationBase }
        // One revolution in 20 seconds, like the NetEase disc.
        return rotationBase + date.timeIntervalSince(rotationStart) * 18
    }

    // MARK: - Title / actions

    /// Song title and artist on the left, heart and comments on the
    /// right, like the official app. No like/comment counts: the
    /// platform data Coda holds does not carry them.
    private var titleRow: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 5) {
                Text(track?.name ?? "")
                    .font(.app(size: 20, weight: .semibold))
                    .lineLimit(1)
                if let track {
                    HStack(spacing: 2) {
                        NowPlayingTrackDestinationLinks(
                            track: track,
                            font: .app(size: 14),
                            color: .white.opacity(0.65),
                            onOpenDestination: onOpenDestination
                        )
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let track {
                LocalHeartButton(track: track, size: 26)
            }
            Button {
                if let track { comments = SongCommentsStore(track: track) }
            } label: {
                Image(systemName: "text.bubble")
                    .font(.system(size: 24))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("歌曲评论")
        }
        .padding(.horizontal, 24)
        .padding(.top, 4)
        .padding(.bottom, 16)
    }

    /// Lyrics mode keeps just the heart and comments above the scrubber,
    /// right-aligned like the official lyrics page.
    private var lyricsActionRow: some View {
        HStack(spacing: 8) {
            Spacer()
            if let track {
                LocalHeartButton(track: track, size: 24)
            }
            Button {
                if let track { comments = SongCommentsStore(track: track) }
            } label: {
                Image(systemName: "text.bubble")
                    .font(.system(size: 23))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("歌曲评论")
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 10)
    }

    /// Small icon row under the transport: playback device, share,
    /// lyrics, add to playlist, more — the official app's bottom row,
    /// mapped to functions Coda actually has.
    private var bottomRow: some View {
        HStack(spacing: 0) {
            CurrentPlaybackDeviceButton(showsName: false,
                                        tint: .white.opacity(0.75),
                                        iconSize: 20)
                .frame(maxWidth: .infinity)

            Group {
                if let url = track?.musicShareURL {
                    ShareLink(item: url) {
                        bottomIcon("square.and.arrow.up")
                    }
                    .accessibilityLabel("分享")
                } else {
                    bottomIcon("square.and.arrow.up").opacity(0.35)
                }
            }
            .frame(maxWidth: .infinity)

            Button {
                withAnimation(.easeInOut(duration: 0.25)) { showsLyrics.toggle() }
            } label: {
                bottomIcon(showsLyrics ? "quote.bubble.fill" : "quote.bubble")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("歌词")
            .frame(maxWidth: .infinity)

            Button {
                if track != nil { showAddToPlaylist = true }
            } label: {
                bottomIcon("text.badge.plus")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("添加到歌单")
            .frame(maxWidth: .infinity)

            Group {
                if let track {
                    NowPlayingTrackMoreMenu(
                        track: track,
                        tint: .white.opacity(0.75),
                        onOpenDestination: onOpenDestination
                    )
                } else {
                    bottomIcon("ellipsis").opacity(0.35)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    private func bottomIcon(_ icon: String) -> some View {
        Image(systemName: icon)
            .font(.system(size: 20, weight: .medium))
            .foregroundStyle(.white.opacity(0.75))
            .frame(width: 48, height: 44)
            .contentShape(Rectangle())
    }

    // MARK: - Transport

    private var transportRow: some View {
        HStack(spacing: 0) {
            Button(action: cycleMode) {
                Image(systemName: modeIcon)
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(modeActive ? Theme.accent : .white.opacity(0.85))
                    .frame(width: 52, height: 56)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(modeLabel)
            .frame(maxWidth: .infinity)

            transportButton("backward.end.fill", size: 27, label: "上一首") { player.previous() }
            Button {
                player.togglePlayPause()
            } label: {
                Group {
                    if player.showsPlaybackLoading {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 42))
                            .offset(x: player.isPlaying ? 0 : 3)
                    }
                }
                .foregroundStyle(.white.opacity(0.92))
                .frame(width: 64, height: 64)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
            .frame(maxWidth: .infinity)

            transportButton("forward.end.fill", size: 27, label: "下一首") { player.next() }

            Button {
                showsQueue = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 52, height: 56)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("播放队列")
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 12)
    }

    private func transportButton(_ icon: String, size: CGFloat, label: String,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size))
                .foregroundStyle(.white.opacity(0.92))
                .frame(width: 56, height: 56)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .frame(maxWidth: .infinity)
    }

    /// One button walks 顺序 → 随机 → 单曲循环 → 顺序, combining the
    /// existing shuffle flag and repeat mode.
    private var modeIcon: String {
        if player.shuffleEnabled { return "shuffle" }
        return player.repeatMode == .one ? "repeat.1" : "repeat"
    }

    private var modeActive: Bool {
        player.shuffleEnabled || player.repeatMode == .one
    }

    private var modeLabel: String {
        if player.shuffleEnabled { return String(localized: "随机播放") }
        return player.repeatMode == .one
            ? String(localized: "单曲循环") : String(localized: "顺序播放")
    }

    private func cycleMode() {
        if player.shuffleEnabled {
            player.toggleShuffle()
            if player.repeatMode != .one { player.repeatMode = .one }
        } else if player.repeatMode == .one {
            player.repeatMode = .off
        } else {
            if player.repeatMode != .off { player.repeatMode = .off }
            player.toggleShuffle()
        }
    }

}


/// NetEase-style lyrics for the vinyl player: centred lines, the active
/// line white and a touch larger, the rest grey — like the official
/// app's lyrics page, not the original player's big left-aligned style.
/// Tap a line to seek to it.
private struct NetEaseLyricsColumn: View {
    let lyrics: ParsedLyrics

    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var cursor = PlayerService.shared.lyricsCursor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 30) {
                    ForEach(Array(lyrics.lines.enumerated()), id: \.element.id) { index, line in
                        lineView(line, isActive: index == cursor.activeIndex)
                            .id(index)
                    }
                }
                .padding(.horizontal, 36)
                .padding(.vertical, 240)
            }
            // Lines fade out at the top and bottom edges, official-style,
            // instead of cutting off hard against the status bar.
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: 110)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 70)
                }
            }
            .onAppear { scrollToActive(proxy, animated: false) }
            .onChange(of: cursor.activeIndex) { _ in
                scrollToActive(proxy, animated: !reduceMotion)
            }
        }
    }

    private func scrollToActive(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let index = cursor.activeIndex else { return }
        if animated {
            withAnimation(.easeInOut(duration: 0.45)) {
                proxy.scrollTo(index, anchor: .center)
            }
        } else {
            proxy.scrollTo(index, anchor: .center)
        }
    }

    @ViewBuilder
    private func lineView(_ line: LyricLine, isActive: Bool) -> some View {
        let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            Color.clear.frame(height: 8)
        } else {
            VStack(spacing: 6) {
                Text(text)
                    .font(.app(size: isActive ? 19 : 17,
                               weight: isActive ? .semibold : .regular))
                    .foregroundStyle(.white.opacity(isActive ? 1 : 0.42))
                    .multilineTextAlignment(.center)
                if let translation = line.translation,
                   !translation.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(translation)
                        .font(.app(size: 14))
                        .foregroundStyle(.white.opacity(isActive ? 0.75 : 0.35))
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { player.seek(to: line.time) }
            .animation(.easeInOut(duration: 0.3), value: isActive)
        }
    }
}
#endif


/// Player heart:收藏 directly into the default local playlist.
private struct LocalHeartButton: View {
    let track: Track
    let size: CGFloat
    @ObservedObject private var store = LocalPlaylistStore.shared
    var body: some View {
        let liked = store.isInDefault(track)
        Button {
            let playlist = store.defaultPlaylist
            let added = store.toggle(track, in: playlist.id)
            ToastCenter.shared.show(added
                ? String(localized: "已收藏到本地歌单「\(playlist.name)」")
                : String(localized: "已从本地歌单移除"))
        } label: {
            Image(systemName: liked ? "heart.fill" : "heart")
                .font(.system(size: size))
                .foregroundStyle(liked ? .red : .white)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("收藏到本地歌单")
    }
}
