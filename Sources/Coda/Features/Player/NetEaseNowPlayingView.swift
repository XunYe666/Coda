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
/// NetEase-style player: blurred artwork backdrop, spinning vinyl with a
/// tonearm, one lyric line under the disc (tap the disc for full lyrics),
/// then the usual actions, scrubber and transport. Playback, lyrics,
/// queue, comments and favorites all reuse the original player's parts.
struct NetEaseNowPlayingView: View {
    let onOpenDestination: (Destination) -> Void
    let onClose: () -> Void

    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var cursor = PlayerService.shared.lyricsCursor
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
                    topBar
                    middle(width: geo.size.width)
                        .frame(maxHeight: .infinity)
                    if !showsLyrics {
                        currentLyricLine
                            .padding(.horizontal, 32)
                            .padding(.bottom, 10)
                    }
                    actionRow
                    NowPlayingScrubber(tint: Theme.accent)
                        .padding(.horizontal, 24)
                    transportRow
                }
                // Clear the status bar + dismiss handle at the top and the
                // home indicator at the bottom; the backdrop itself runs
                // edge to edge (see ignoresSafeArea below).
                .padding(.top, geo.safeAreaInsets.top + 22)
                .padding(.bottom, geo.safeAreaInsets.bottom + 14)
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
            .opacity(0.75)
            Color.black.opacity(0.45)
        }
        .frame(width: size.width, height: size.height)
        .ignoresSafeArea()
        .clipped()
        .accessibilityHidden(true)
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(alignment: .top, spacing: 8) {
            Button(action: onClose) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("收起播放页")

            VStack(spacing: 3) {
                Text(track?.name ?? "")
                    .font(.app(size: 17, weight: .bold))
                    .lineLimit(1)
                if let track {
                    HStack(spacing: 2) {
                        NowPlayingTrackDestinationLinks(
                            track: track,
                            font: .app(size: 13),
                            color: .white.opacity(0.75),
                            onOpenDestination: onOpenDestination
                        )
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 4)

            if let track {
                NowPlayingTrackMoreMenu(
                    track: track,
                    tint: .white,
                    onOpenDestination: onOpenDestination
                )
                .frame(width: 44, height: 44)
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal, 8)
    }

    // MARK: - Disc / lyrics

    @ViewBuilder
    private func middle(width: CGFloat) -> some View {
        if showsLyrics {
            ZStack(alignment: .bottomTrailing) {
                if let lyrics = player.lyrics, !lyrics.isEmpty {
                    AppleMusicLyricsColumn(lyrics: lyrics)
                        .id(player.currentTrack?.id)
                        .environment(\.nowPlayingLyricsPresented, true)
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
        let size = min(max(width - 84, 220), 330)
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
        .padding(.top, 26)
    }

    private func vinyl(size: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(Color(red: 0.07, green: 0.07, blue: 0.08))
                .overlay(Circle().stroke(.white.opacity(0.10), lineWidth: 6))
                .shadow(color: .black.opacity(0.5), radius: 24, y: 14)
            ForEach([0.93, 0.86, 0.79, 0.72], id: \.self) { fraction in
                Circle()
                    .stroke(.white.opacity(0.07), lineWidth: 1.5)
                    .frame(width: size * fraction, height: size * fraction)
            }
            CachedAsyncImage(url: artworkURL, animated: false) {
                ZStack {
                    Color.white.opacity(0.08)
                    Image(systemName: "music.note")
                        .foregroundStyle(.white.opacity(0.4))
                }
            }
            .frame(width: size * 0.62, height: size * 0.62)
            .clipShape(Circle())
            Circle()
                .fill(.white.opacity(0.9))
                .frame(width: 14, height: 14)
        }
        .frame(width: size, height: size)
    }

    /// Pivot at the disc's top-right; the arm rests on the grooves while
    /// playing and lifts away when paused.
    private func tonearm(discSize: CGFloat) -> some View {
        let length = discSize * 0.52
        return VStack(spacing: 0) {
            ZStack {
                Circle()
                    .fill(Color(red: 0.85, green: 0.85, blue: 0.88))
                    .frame(width: 34, height: 34)
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                Circle()
                    .fill(Color(red: 0.45, green: 0.45, blue: 0.5))
                    .frame(width: 14, height: 14)
            }
            Capsule()
                .fill(Color(red: 0.88, green: 0.88, blue: 0.9))
                .frame(width: 7, height: length)
                .overlay(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color(red: 0.88, green: 0.88, blue: 0.9))
                        .frame(width: 20, height: 26)
                        .offset(y: 8)
                }
        }
        .rotationEffect(.degrees(player.isPlaying ? 27 : 6), anchor: .top)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.55), value: player.isPlaying)
        .offset(x: 6, y: -30)
    }

    private func rotationAngle(at date: Date) -> Double {
        guard let rotationStart else { return rotationBase }
        // One revolution in 20 seconds, like the NetEase disc.
        return rotationBase + date.timeIntervalSince(rotationStart) * 18
    }

    private var currentLyricLine: some View {
        let line = cursor.activeIndex.flatMap { index -> String? in
            guard let lines = player.lyrics?.lines, lines.indices.contains(index) else { return nil }
            let text = lines[index].text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
        return Text(line ?? "点唱片看歌词")
            .font(.app(size: 15))
            .foregroundStyle(.white.opacity(line == nil ? 0.45 : 0.92))
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .frame(height: 22)
            .animation(.easeInOut(duration: 0.25), value: line)
    }

    // MARK: - Actions

    private var actionRow: some View {
        HStack(spacing: 0) {
            if let track {
                PlayerFavoriteButton(
                    track: track, size: 24, side: 48, tint: .white,
                    onOpen: { showAddToPlaylist = true }
                )
                .frame(maxWidth: .infinity)
            }
            Button {
                if let track { comments = SongCommentsStore(track: track) }
            } label: {
                Image(systemName: "text.bubble")
                    .font(.system(size: 22))
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("歌曲评论")
            .frame(maxWidth: .infinity)

            if let url = track?.musicShareURL {
                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 21))
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("分享")
                .frame(maxWidth: .infinity)
            }

            if let track {
                NowPlayingTrackMoreMenu(
                    track: track,
                    tint: .white,
                    onOpenDestination: onOpenDestination
                )
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 2)
    }

    // MARK: - Transport

    private var transportRow: some View {
        HStack(spacing: 0) {
            Button(action: cycleMode) {
                Image(systemName: modeIcon)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(modeActive ? Theme.accent : .white)
                    .frame(width: 52, height: 52)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(modeLabel)
            .frame(maxWidth: .infinity)

            transportButton("backward.fill", size: 30, label: "上一首") { player.previous() }
            Button {
                player.togglePlayPause()
            } label: {
                ZStack {
                    Circle().stroke(.white.opacity(0.85), lineWidth: 1.5)
                    if player.showsPlaybackLoading {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 26))
                            .offset(x: player.isPlaying ? 0 : 2)
                    }
                }
                .frame(width: 62, height: 62)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
            .frame(maxWidth: .infinity)

            transportButton("forward.fill", size: 30, label: "下一首") { player.next() }

            Button {
                showsQueue = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 20, weight: .medium))
                    .frame(width: 52, height: 52)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("播放队列")
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 16)
    }

    private func transportButton(_ icon: String, size: CGFloat, label: String,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size))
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
#endif
