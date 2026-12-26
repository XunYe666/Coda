import SwiftUI

/// 音质切换, opened from the player's quality badge: the current song's
/// own platform tiers in the official app's layout — the two top tiers as
/// cards, the rest as rows, lower tiers behind 展开全部. Picking a tier
/// switches playback and sets it as the expected quality, exactly like
/// choosing it in 音源优选 (which lives in Settings now).
struct QualitySwitchSheet: View {
    let track: Track
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var settings = SettingsManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var options: [AudioQualityOption] = []
    @State private var state = LoadState.loading
    @State private var expanded = false
    @State private var showsNetworkSettings = false
    /// The official interface returned no tiers (a local, podcast or
    /// cross-platform track): show every tier as an expected-quality
    /// choice instead of an empty sheet.
    @State private var isFallback = false

    private enum LoadState: Equatable {
        case loading, loaded, failed(String)
    }

    private var isNetEase: Bool { track.provider == .netease }

    /// Card tiers first, then rows, then the folded lower tiers.
    private var cardOptions: [AudioQualityOption] {
        [.sky, .jymaster].compactMap { quality in options.first { $0.quality == quality } }
    }

    private var rowOptions: [AudioQualityOption] {
        [.jyeffect, .hires, .lossless].compactMap { quality in options.first { $0.quality == quality } }
    }

    private var foldedOptions: [AudioQualityOption] {
        [.exhigh, .higher, .standard].compactMap { quality in options.first { $0.quality == quality } }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if showsNetworkSettings {
                    Form { PlaybackQualitySection() }
                        .scrollContentBackground(.hidden)
                        .frame(height: 320)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                content
                spatialCard
            }
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 28)
        }
        .background(Color(red: 0.09, green: 0.09, blue: 0.10).ignoresSafeArea())
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        #if os(iOS)
        .presentationDetents([.fraction(0.74), .large])
        .presentationDragIndicator(.visible)
        #else
        .frame(minWidth: 480, idealWidth: 520, minHeight: 560, idealHeight: 640)
        #endif
        .disabled(player.isSwitchingAudioQuality)
        .overlay {
            if player.isSwitchingAudioQuality {
                ProgressView("正在切换音质…")
                    .padding(16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .task { await load() }
        .onChange(of: player.currentTrack?.id) { id in
            if id != track.id { dismiss() }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("当前歌曲音质")
                .font(.app(size: 20, weight: .bold))
            Spacer()
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showsNetworkSettings.toggle() }
            } label: {
                Text("设置不同网络音质")
                    .font(.app(size: 14))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).tint(.white)
                Text("正在获取音质…").foregroundStyle(.white.opacity(0.6))
            }
            .frame(maxWidth: .infinity, minHeight: 160)
        case .failed(let reason):
            Text(reason)
                .font(.appText(.callout))
                .foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: .infinity, minHeight: 160)
        case .loaded:
            if options.isEmpty {
                Text("官方音源暂无可播放音质")
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                if isFallback {
                    Text("这首歌官方未返回档位，按期望音质切换，播放时自动找能达到的最高音质")
                        .font(.app(size: 12.5))
                        .foregroundStyle(.white.opacity(0.5))
                }
                if !cardOptions.isEmpty {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(cardOptions) { option in card(option) }
                    }
                }
                VStack(spacing: 4) {
                    ForEach(rowOptions) { option in row(option) }
                    if expanded {
                        ForEach(foldedOptions) { option in row(option) }
                    }
                }
                if !foldedOptions.isEmpty {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
                    } label: {
                        HStack(spacing: 4) {
                            Text(expanded ? "收起" : "展开全部")
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .font(.app(size: 14))
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Tier presentation

    private func name(_ quality: AudioQuality) -> String {
        if isNetEase, let brand = quality.brandName(.netease) { return brand }
        return quality.displayName
    }

    private func englishName(_ quality: AudioQuality) -> String? {
        guard isNetEase else { return nil }
        switch quality {
        case .sky: return "Surround Audio"
        case .jymaster: return "Master"
        case .jyeffect: return "Spatial Audio"
        case .lossless: return "SQ"
        default: return nil
        }
    }

    private func detail(_ quality: AudioQuality) -> String {
        switch quality {
        case .sky: return String(localized: "环绕音感 最高5.1声道")
        case .jymaster: return String(localized: "极致细节 192kHz/24bit")
        case .jyeffect: return String(localized: "高频细节还原与清晰沉浸感，96kHz/24bit")
        case .hires: return String(localized: "高解析度无损，最高192kHz/24bit")
        case .lossless: return String(localized: "高保真无损音质，最高48kHz/16bit")
        case .exhigh: return "320kbps"
        case .higher: return "192kbps"
        case .standard: return "128kbps"
        }
    }

    /// NetEase's membership tag for the tier, as the official sheet shows.
    private func membershipTag(_ quality: AudioQuality) -> String? {
        guard isNetEase else { return nil }
        switch quality {
        case .sky, .jymaster: return "SVIP"
        case .jyeffect, .hires, .lossless: return "VIP"
        default: return nil
        }
    }

    private func isCurrent(_ quality: AudioQuality) -> Bool {
        guard player.currentTrack?.id == track.id else { return false }
        if !isFallback {
            guard player.currentExternalSourceID == nil,
                  !player.playsDownloadedCopy, !player.playsCachedCopy else { return false }
        }
        if let served = player.servedQuality.flatMap(AudioQuality.init(rawValue:)) {
            return served == quality
        }
        if case .quality(let level)? = player.audioQualityBadgeState {
            return AudioQuality(rawValue: level) == quality
        }
        return false
    }

    private var gold: Color { Color(red: 0.93, green: 0.78, blue: 0.45) }

    private func card(_ option: AudioQualityOption) -> some View {
        let current = isCurrent(option.quality)
        return Button { choose(option.quality) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    Image(systemName: option.quality == .sky ? "waveform" : "opticaldisc")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(gold)
                    Spacer()
                    if let tag = membershipTag(option.quality) {
                        Text(tag)
                            .font(.app(size: 10, weight: .bold))
                            .foregroundStyle(gold)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(gold.opacity(0.16), in: Capsule())
                    }
                }
                .padding(.bottom, 10)
                Text(name(option.quality))
                    .font(.app(size: 17, weight: .semibold))
                if let english = englishName(option.quality) {
                    Text(english).font(.app(size: 15))
                }
                Text(detail(option.quality))
                    .font(.app(size: 12))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(2)
                if let warning = option.warning {
                    Text(warning)
                        .font(.app(size: 11))
                        .foregroundStyle(.red.opacity(0.9))
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color.white.opacity(0.07),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(current ? Theme.accent : .white.opacity(0.06),
                                  lineWidth: current ? 1.5 : 1)
            }
            .opacity(option.isPlayable || current ? 1 : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!option.isPlayable)
    }

    private func row(_ option: AudioQualityOption) -> some View {
        let current = isCurrent(option.quality)
        return Button { choose(option.quality) } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(Color.white.opacity(0.08))
                    if option.quality == .lossless {
                        Text("SQ")
                            .font(.app(size: 13, weight: .semibold))
                            .foregroundStyle(Color(red: 0.92, green: 0.72, blue: 0.66))
                    } else {
                        Image(systemName: rowSymbol(option.quality))
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(gold)
                    }
                }
                .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(name(option.quality))
                            .font(.app(size: 16, weight: .medium))
                        if let english = englishName(option.quality) {
                            Text(english).font(.app(size: 15))
                        }
                        if let tag = membershipTag(option.quality) {
                            Text(tag)
                                .font(.app(size: 9, weight: .bold))
                                .foregroundStyle(gold)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(gold.opacity(0.16), in: Capsule())
                        }
                        if current {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    Text(detail(option.quality))
                        .font(.app(size: 12.5))
                        .foregroundStyle(.white.opacity(0.45))
                    if let warning = option.warning {
                        Text(warning)
                            .font(.app(size: 11))
                            .foregroundStyle(.red.opacity(0.9))
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 10)
            .opacity(option.isPlayable || current ? 1 : 0.45)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!option.isPlayable)
    }

    private func rowSymbol(_ quality: AudioQuality) -> String {
        switch quality {
        case .jyeffect: return "diamond.fill"
        case .hires: return "waveform"
        case .exhigh: return "hifispeaker.fill"
        default: return "music.note"
        }
    }

    /// The bottom toggle card. This is the real 优先全景声 setting; there
    /// is no 悦耳人声 processing to switch.
    private var spatialCard: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("优先全景声")
                    .font(.app(size: 16, weight: .medium))
                Text("先查找全景声版本，没有时按期望音质播放，从下一首歌开始生效")
                    .font(.app(size: 12.5))
                    .foregroundStyle(.white.opacity(0.45))
            }
            Spacer()
            Toggle("", isOn: $settings.preferSpatialAudio)
                .labelsHidden()
                .accessibilityLabel("优先全景声")
        }
        .padding(16)
        .background(Color.white.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Data and actions

    private func load() async {
        guard DownloadManager.shared.network.connected else {
            state = .failed(String(localized: "没有网络连接"))
            return
        }
        do {
            let loaded = try await MusicLibrary.songAudioQualityOptions(id: track.id)
            guard !Task.isCancelled else { return }
            options = track.provider.descriptor.namesOwnQualityTiers
                ? loaded : AudioQualityOption.unified(loaded)
            if options.isEmpty { useFallbackTiers() }
            state = .loaded
        } catch {
            guard !Task.isCancelled else { return }
            useFallbackTiers()
            state = .loaded
        }
    }

    private func useFallbackTiers() {
        isFallback = true
        options = AudioQuality.allCases.map {
            AudioQualityOption(quality: $0, title: $0.displayName)
        }
    }

    /// Same as choosing the official tier in 音源优选: it becomes the
    /// expected quality and playback moves to it at the current position.
    private func choose(_ quality: AudioQuality) {
        guard player.currentTrack?.id == track.id, !isCurrent(quality) else { return }
        if isFallback || (player.currentExternalSourceID == nil && !player.playsDownloadedCopy) {
            Task { await player.switchAudioQuality(to: quality, alwaysHighest: false) }
        } else {
            settings.alwaysHighestAudioQuality = false
            settings.audioQuality = quality
            Task { await player.switchSource(to: .official(quality)) }
        }
    }
}
