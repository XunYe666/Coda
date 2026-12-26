import SwiftUI

/// A song waiting for the user to pick where its download comes from.
struct DownloadSourceRequest: Identifiable {
    let id = UUID()
    let track: Track
    /// 音质切换 only (the player badge), not the full 音源优选 page.
    var qualityOnly = false
}

/// The small sheet a single-song download opens: only the quality tiers.
/// Picking one downloads at that tier, with the source chosen automatically
/// in list order (the same resolution as a direct download).
struct DownloadQualityPicker: View {
    let track: Track
    @ObservedObject private var settings = SettingsManager.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text("下载音质").font(.app(size: 19, weight: .semibold))
                Text("\(track.name) · \(track.artistNames)")
                    .font(.appText(.subheadline)).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 12)

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(AudioQuality.allCases.reversed()), id: \.self) { quality in
                        Button { download(quality: quality) } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(quality.brandName(track.provider) ?? quality.displayName)
                                        .font(.app(size: 16, weight: .medium))
                                        .foregroundStyle(.primary)
                                    Text(Self.spec(quality))
                                        .font(.app(size: 12.5)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if quality == settings.preferredDownloadQuality {
                                    Text("默认")
                                        .font(.appText(.caption2, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Theme.accent.opacity(0.12), in: Capsule())
                                }
                                Image(systemName: "arrow.down.circle")
                                    .foregroundStyle(Theme.accent)
                            }
                            .padding(.horizontal, 20).padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if quality != .standard {
                            Divider().padding(.leading, 20)
                        }
                    }
                }
            }

            Text("选好音质后自动挑选能达到该音质的音源下载。")
                .font(.app(size: 12.5)).foregroundStyle(.secondary)
                .padding(.horizontal, 20).padding(.vertical, 12)
        }
        // Clear glass sheet, same recipe as the tab bar / mini player;
        // the concentration slider tints it.
        .compatGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        #if os(iOS)
        .modifier(ClearSheetBackground())
        .presentationDetents([.fraction(0.58), .large])
        .presentationDragIndicator(.visible)
        #else
        .frame(width: 400, height: 520)
        #endif
    }

    private static func spec(_ quality: AudioQuality) -> String {
        switch quality {
        case .jymaster: return "Master · 192kHz/24bit"
        case .sky: return "Surround Audio · 最高 5.1 声道"
        case .jyeffect: return "Spatial Audio · 96kHz/24bit"
        case .hires: return "Hi-Res · 96kHz/24bit"
        case .lossless: return "SQ · 48kHz/16bit"
        case .exhigh: return "320kbps"
        case .higher: return "192kbps"
        case .standard: return "128kbps"
        }
    }

    private func download(quality: AudioQuality) {
        let track = track
        dismiss()
        MeteredDownloadCenter.shared.confirmNetwork(bulk: false, count: 1, network: DownloadManager.shared.network) { metered in
            ToastCenter.shared.show(String(localized: "正在下载中：\(track.name)（\(quality.displayName)）"))
            Task { await DownloadManager.shared.enqueue(track: track, quality: quality.rawValue, allowsMetered: metered) }
        }
    }
}

/// One section per enabled custom source, one row per platform and tier.
/// Rows show what is already known; tapping one without an address asks
/// for it (one request), tapping one with an address picks it.
struct CustomSourceSections: View {
    @ObservedObject var search: DownloadSourceSearch
    var bestPin: CustomSourcePin?
    var currentPin: CustomSourcePin?
    let action: (CustomSourcePin, DownloadCandidateResult.Found) -> Void

    var body: some View {
        ForEach(search.sources) { source in
            Section {
                if let failure = source.failure {
                    Text(failure).font(.appText(.callout)).foregroundStyle(.secondary)
                } else if source.platforms.isEmpty {
                    if source.isLoading {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("正在加载音源").foregroundStyle(.secondary)
                        }
                    } else {
                        Text("尚未加载，查询时载入").font(.appText(.callout)).foregroundStyle(.secondary)
                    }
                }
                ForEach(source.platforms) { platform in
                    ForEach(platform.rows) { row in
                        candidateRow(row, platform: platform)
                    }
                }
            } header: {
                HStack(spacing: 6) {
                    Text(source.name)
                    if source.isLoading, source.failure == nil { ProgressView().controlSize(.mini) }
                }
            }
        }
    }

    private func candidateRow(_ row: DownloadSourceSearch.Row, platform: DownloadSourceSearch.Platform) -> some View {
        let requested = CustomSourcePin.quality(token: row.pin.token)
        let found: DownloadCandidateResult.Found? = if case .found(let value)? = row.result { value } else { nil }
        let isCurrent = row.pin == currentPin
        // The row that is playing stays visible as such even when its own
        // check failed (a slow server, say): playback already reached it.
        let detail: String = {
            if row.isQuerying { return String(localized: "正在查询…") }
            if isCurrent, found == nil, row.result != nil {
                return String(localized: "正在播放 · 本次查询：\(Self.detail(row.result, requested: requested))")
            }
            return Self.detail(row.result, requested: requested)
        }()
        let canAsk = found == nil && !row.isQuerying
        return Button {
            if let found { action(row.pin, found) } else if canAsk { search.query(row.pin) }
        } label: {
            SourceOptionLabel(title: "\(platform.name) · \(CustomSourcePin.tokenTitle(row.pin.token))",
                              detail: detail, warning: Self.warning(row.result, requested: requested),
                              isLoading: row.isQuerying, isAvailable: found != nil || isCurrent || canAsk,
                              isBest: row.pin == bestPin, isCurrent: isCurrent)
        }
        .buttonStyle(.plain)
        .disabled(found == nil && !canAsk)
    }

    static func detail(_ result: DownloadCandidateResult?, requested: AudioQuality) -> String {
        switch result {
        case nil:
            return String(localized: "未查询 · 点按查询")
        case .failed(let reason):
            return reason
        case .found(let found):
            var parts = [AudioQualityOption.unifiedTitle(quality: found.quality, bitrate: found.bitrate, estimated: true)]
            if let format = found.format { parts.append(format.rawValue.uppercased()) }
            if let size = found.byteCount { parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) }
            if found.elapsed > 0 { parts.append(String(format: String(localized: "%.1f 秒"), found.elapsed)) }
            if found.isEncrypted { parts.append(String(localized: "加密流")) }
            // A tier below the one asked for is told apart in red, below.
            if AudioQualityOption.isBelow(found.quality, requested) { parts.removeFirst() }
            return parts.joined(separator: " · ")
        }
    }

    /// The red line for a file below the tier the source names.
    static func warning(_ result: DownloadCandidateResult?, requested: AudioQuality) -> String? {
        guard case .found(let found)? = result, AudioQualityOption.isBelow(found.quality, requested) else { return nil }
        return AudioQualityOption(quality: requested, title: "")
            .served(found.quality, title: AudioQualityOption.unifiedTitle(quality: found.quality, bitrate: found.bitrate, estimated: true))
            .warning
    }
}

/// A source row: title, a detail line, and its state on the trailing edge.
struct SourceOptionLabel: View {
    let title: String
    let detail: String
    /// In red under the detail: no permission, or a tier the file does not hold.
    var warning: String? = nil
    var isLoading = false
    var isAvailable = true
    var isBest = false
    var isCurrent = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).foregroundStyle(isAvailable || isLoading ? .primary : .secondary)
                    if isBest {
                        Text("最佳")
                            .font(.appText(.caption2, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Theme.accent.opacity(0.12), in: Capsule())
                    }
                }
                if !detail.isEmpty {
                    Text(detail).font(.appText(.caption)).foregroundStyle(.secondary).lineLimit(2)
                }
                if let warning, !warning.isEmpty {
                    Text(warning).font(.appText(.caption)).foregroundStyle(.red).lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if isLoading {
                ProgressView().controlSize(.small)
            } else if isCurrent {
                Image(systemName: "checkmark").font(.appText(.body, weight: .semibold)).foregroundStyle(Theme.accent)
            } else if isAvailable {
                Image(systemName: "chevron.right").font(.appText(.caption, weight: .semibold)).foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}


/// iOS 16.4+ sheet chrome: clear background so the glass shows through,
/// rounded corners to match. Older systems keep the default sheet.
private struct ClearSheetBackground: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 16.4, *) {
            content
                .presentationBackground(.clear)
                .presentationCornerRadius(24)
        } else {
            content
        }
        #else
        content
        #endif
    }
}
