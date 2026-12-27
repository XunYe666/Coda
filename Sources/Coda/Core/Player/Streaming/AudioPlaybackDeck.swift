// SPDX-License-Identifier: GPL-3.0-only
// Adapted from MeloX a41ea0e1 and 8dc11423 (GPL-3.0-only). See ThirdPartyNotices/MeloX.md.
@preconcurrency import AVFoundation
import AudioToolbox

enum AudioPlaybackState: Equatable { case idle, loading, paused, playing }

@MainActor
final class AudioPlaybackDeck: NSObject, @preconcurrency AudioPlayerDelegate {
    var onStateChanged: (() -> Void)?
    var onSeekCompleted: (() -> Void)?
    var onEnded: (() -> Void)?
    var onFailure: ((Error) -> Void)?

    private(set) var state: AudioPlaybackState = .idle
    private(set) var itemIdentifier: Int?
    private(set) var itemID: UUID?
    private(set) var error: Error?
    private(set) var channelCount: AVAudioChannelCount = 2
    private var player: AudioPlayer?
    private var loadContinuation: CheckedContinuation<Bool, Never>?
    /// The item still waiting for its first audio, while a start deadline runs.
    private var startingID: UUID?
    private var source: URL?
    private var finishedPosition: TimeInterval?
    private var currentEntryID: AudioEntryId?
    private var initialSeek: TimeInterval?
    private var isSeeking = false
    private var wantsPlayback = false
    private var playbackRate: Float = 1
    private var outputVolume: Float = 1
    var httpDataSink: ((HTTPAudioDataChunk) -> Void)?
    var sampleSink: ((AVAudioPCMBuffer) -> Void)?
    /// The three-band EQ AutoMix moves during a hand-over; flat otherwise.
    private let autoMixEqualizer = AutoMixEqualizerProcessor()
    private let userEqualizer = UserEqualizerProcessor()

    var hasCurrentItem: Bool { itemID != nil }
    var sourceURL: URL? { source }
    var isReady: Bool { state == .playing || state == .paused }
    var currentPlaybackTime: TimeInterval? {
        guard let player, !isSeeking, initialSeek == nil, loadContinuation == nil else { return nil }
        return finishedPosition ?? max(player.progress, 0)
    }
    func playbackDuration(referenceDuration: TimeInterval) -> TimeInterval? {
        Self.validatedDuration(player?.exactDuration, referenceDuration: referenceDuration)
    }

    /// Some external streams contain bogus packet/frame counts. Even a parser's
    /// "exact" duration must agree with the catalog before replacing its clock.
    /// Shorter media remains valid (for example a 30-second preview).
    static func validatedDuration(_ duration: TimeInterval?, referenceDuration: TimeInterval) -> TimeInterval? {
        guard let duration, duration.isFinite, duration > 0 else { return nil }
        if referenceDuration.isFinite, referenceDuration > 0,
           duration > referenceDuration + max(30, referenceDuration * 0.2) {
            return nil
        }
        return duration
    }
    var rate: Float {
        get { state == .playing ? playbackRate : 0 }
        set {
            if newValue == 0 { pause() }
            else {
                playbackRate = newValue
                player?.rate = newValue
                play()
            }
        }
    }
    var volume: Float {
        get { outputVolume }
        set {
            outputVolume = newValue
            if isReady { player?.volume = newValue }
        }
    }

    /// - Parameter startTimeout: fails the item, as a player error would, when
    ///   no audio has started this long after loading began.
    func load(_ source: URL, identifier: Int? = nil,
              startAt: TimeInterval = 0, autoplay: Bool = false, bufferDuration: TimeInterval = 8,
              startTimeout: TimeInterval? = nil) async -> Bool {
        clear()
        let id = UUID()
        itemID = id
        if let startTimeout {
            startingID = id
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(startTimeout * 1_000_000_000))
                guard let self, self.startingID == id, self.itemID == id else { return }
                self.failStart(URLError(.timedOut), stopsPlayer: true)
            }
        }
        itemIdentifier = identifier
        self.source = source
        wantsPlayback = autoplay
        // Starting from 0 does not need an initial seek; forcing seek(to: 0)
        // tears down the freshly opened AudioFileStream and triggers a second
        // HTTP GET from byte 0 right after the first audio arrives.
        initialSeek = startAt > 0 ? startAt : nil
        isSeeking = startAt > 0
        transition(to: .loading)
        let format = await AudioPlaybackFormat.load(from: source)
        // The start deadline may have passed while the format was read.
        guard itemID == id, error == nil, !Task.isCancelled else { return false }
        let player = AudioPlayer(
            configuration: AudioPlayerConfiguration(
                bufferSizeInSeconds: max(bufferDuration, 8),
                secondsRequiredToStartPlaying: 0.3, gracePeriodAfterSeekInSeconds: 0.1),
            outputFormat: format, httpDataSink: httpDataSink)
        self.player = player
        channelCount = format?.channelCount ?? 2
        player.volume = 0
        player.delegate = self
        autoMixEqualizer.attach(to: player)
        userEqualizer.attach(to: player)
        if let sampleSink {
            player.frameFiltering.add(entry: "coda.spectrum") { buffer, _ in sampleSink(buffer) }
        }
        return await withCheckedContinuation { continuation in
            loadContinuation = continuation
            player.play(url: source)
        }
    }

    func play() {
        wantsPlayback = true
        #if os(iOS)
        zzTrace("deck.play playerState=\(String(describing: player?.state)) progress=\(String(describing: player?.progress))")
        #endif
        if player?.state == .stopped { seek(to: 0) }
        player?.resume()
        // resume() can fail while the system audio session is unavailable.
        // Only report playing once the underlying player accepted the resume.
        if isReady, let player, player.state != .paused { transition(to: .playing) }
    }

    /// Resumes without the restart `play()` gives a finished item.
    func resumeInPlace() {
        wantsPlayback = true
        player?.resume()
        if isReady, let player, player.state != .paused { transition(to: .playing) }
    }

    func play(atRate rate: Float) { self.rate = rate }

    func setAutoMixEqualizer(lowGain: Float, midGain: Float, highGain: Float) {
        autoMixEqualizer.setGains(low: lowGain, mid: midGain, high: highGain)
    }

    func resetAutoMixEqualizer() { setAutoMixEqualizer(lowGain: 0, midGain: 0, highGain: 0) }

    func pause() {
        wantsPlayback = false
        // A muted initial load or seek keeps decoding until it can settle at the requested sample.
        if !isSeeking, loadContinuation == nil {
            player?.pause()
            if hasCurrentItem { transition(to: .paused) }
        }
    }

    func seek(to seconds: TimeInterval) {
        guard let player else { initialSeek = max(seconds, 0); return }
        isSeeking = true
        finishedPosition = nil
        player.volume = 0
        transition(to: .loading)
        if player.state == .stopped, let source {
            initialSeek = max(seconds, 0)
            currentEntryID = nil
            player.play(url: source)
            return
        }
        player.seek(to: max(seconds, 0))
        player.resume()
    }

    func clear() {
        itemID = nil
        itemIdentifier = nil
        source = nil
        finishedPosition = nil
        currentEntryID = nil
        player?.delegate = nil
        player?.stop()
        player = nil
        initialSeek = nil
        isSeeking = false
        wantsPlayback = false
        playbackRate = 1
        error = nil
        startingID = nil
        resetAutoMixEqualizer()
        loadContinuation?.resume(returning: false)
        loadContinuation = nil
        transition(to: .idle)
    }

    private func transition(to newState: AudioPlaybackState) {
        guard state != newState else { return }
        state = newState
        onStateChanged?()
    }

    func audioPlayerDidStartPlaying(player: AudioPlayer, with entryId: AudioEntryId) {
        guard player === self.player else { return }
        currentEntryID = entryId
        guard let target = initialSeek else { return }
        initialSeek = nil
        player.seek(to: target)
    }

    func audioPlayerStateChanged(player: AudioPlayer,
                                 with newState: AudioPlayerState, previous: AudioPlayerState) {
        guard player === self.player else { return }
        switch newState {
        case .playing:
            guard initialSeek == nil, !player.isSeeking, player.state == .playing else { return }
            let completedSeek = isSeeking
            isSeeking = false
            if !wantsPlayback { player.pause() }
            player.volume = outputVolume
            transition(to: wantsPlayback ? .playing : .paused)
            startingID = nil
            loadContinuation?.resume(returning: true)
            loadContinuation = nil
            if completedSeek { onSeekCompleted?() }
        case .bufferring, .running:
            transition(to: .loading)
        case .paused:
            if !isSeeking { transition(to: .paused) }
        case .ready, .stopped, .error, .disposed:
            break
        }
    }

    func audioPlayerDidFinishPlaying(player: AudioPlayer, entryId: AudioEntryId,
                                     stopReason: AudioPlayerStopReason, progress: Double, duration: Double) {
        #if os(iOS)
        zzTrace("deck.didFinish reason=\(stopReason) progress=\(progress) duration=\(duration) same=\(player === self.player) entryMatch=\(currentEntryID == entryId)")
        #endif
        guard player === self.player, currentEntryID == entryId, stopReason == .eof else { return }
        finishedPosition = progress
        isSeeking = false
        wantsPlayback = false
        loadContinuation?.resume(returning: false)
        loadContinuation = nil
        transition(to: .paused)
        onEnded?()
    }
    func audioPlayerUnexpectedError(player: AudioPlayer, error: AudioPlayerError) {
        guard player === self.player else { return }
        failStart(error, stopsPlayer: false)
    }

    /// The item cannot play: a player error, or no audio before the start deadline.
    private func failStart(_ error: Error, stopsPlayer: Bool) {
        startingID = nil
        if stopsPlayer {
            player?.delegate = nil
            player?.stop()
        }
        self.error = error
        isSeeking = false
        wantsPlayback = false
        transition(to: .paused)
        loadContinuation?.resume(returning: false)
        loadContinuation = nil
        onFailure?(error)
    }
    func audioPlayerDidFinishBuffering(player: AudioPlayer, with entryId: AudioEntryId) {}
    func audioPlayerDidCancel(player: AudioPlayer, queuedItems: [AudioEntryId]) {}
    func audioPlayerDidReadMetadata(player: AudioPlayer, metadata: [String: String]) {}
}


/// The deck's three-band hand-over EQ (MeloX `AudioEqualizerProcessor`,
/// without the user equalizer Coda does not offer).
@MainActor
final class AutoMixEqualizerProcessor {
    private var equalizer: AVAudioUnitEQ?

    func attach(to player: AudioPlayer) {
        let equalizer = AVAudioUnitEQ(numberOfBands: 3)
        for (band, frequency) in zip(equalizer.bands, [120.0, 1_500, 7_000]) {
            band.filterType = .parametric
            band.frequency = Float(frequency)
            band.bandwidth = 1.4
            band.gain = 0
            band.bypass = false
        }
        self.equalizer = equalizer
        player.attach(nodes: [equalizer])
    }

    func setGains(low: Float, mid: Float, high: Float) {
        guard let equalizer else { return }
        for (band, gain) in zip(equalizer.bands, [low, mid, high]) { band.gain = gain }
    }
}

/// 专业音效: the user's 10-band parametric EQ + preamp, applied live.
@MainActor
final class UserEqualizerProcessor {
    static let frequencies: [Float] = [32, 64, 125, 250, 500, 1_000, 2_000, 4_000, 8_000, 16_000]
    static let changedNotification = Notification.Name("coda.equalizerChanged")
    private var equalizer: AVAudioUnitEQ?
    private var reverb: AVAudioUnitReverb?
    private var spatial: AVAudioUnitEffect?
    private var dynamics: AVAudioUnitEffect?
    private var observer: NSObjectProtocol?

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: "eq.enabled") as? Bool ?? false
    }
    static var gains: [Float] {
        let stored = UserDefaults.standard.array(forKey: "eq.gains") as? [Double] ?? []
        return frequencies.indices.map { stored.indices.contains($0) ? Float(stored[$0]) : 0 }
    }
    static var preamp: Float {
        Float(UserDefaults.standard.double(forKey: "eq.preamp"))
    }

    func attach(to player: AudioPlayer) {
        let equalizer = AVAudioUnitEQ(numberOfBands: Self.frequencies.count)
        for (band, frequency) in zip(equalizer.bands, Self.frequencies) {
            band.filterType = .parametric
            band.frequency = frequency
            band.bandwidth = 1.0
            band.bypass = false
        }
        self.equalizer = equalizer
        let reverb = AVAudioUnitReverb()
        self.reverb = reverb
        // mihua17/Coda Studio DSP: spatial/tube/exciter AU + dynamics.
        let spatial = CodaSpatialAUAudioUnit.makeEffectNode()
        self.spatial = spatial
        let dynamics = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
            componentType: kAudioUnitType_Effect,
            componentSubType: kAudioUnitSubType_DynamicsProcessor,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0, componentFlagsMask: 0))
        self.dynamics = dynamics
        apply()
        player.attach(nodes: [equalizer, reverb, dynamics, spatial])
        if observer == nil {
            observer = NotificationCenter.default.addObserver(
                forName: Self.changedNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.apply() }
            }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    private func apply() {
        guard let equalizer else { return }
        let defaults = UserDefaults.standard
        equalizer.globalGain = Self.isEnabled ? Self.preamp : 0
        for (band, gain) in zip(equalizer.bands, Self.gains) {
            band.gain = Self.isEnabled ? gain : 0
        }
        if let reverb {
            let kind = defaults.string(forKey: "eq.reverbKind") ?? "off"
            reverb.wetDryMix = Self.isEnabled ? Float(defaults.double(forKey: "eq.reverbWet")) : 0
            let preset: AVAudioUnitReverbPreset
            switch kind {
            case "jazzClub": preset = .mediumHall
            case "concertHall": preset = .largeHall
            case "liveArena": preset = .largeHall2
            case "cinema": preset = .largeChamber
            case "cathedral": preset = .cathedral
            default: preset = .smallRoom
            }
            reverb.loadFactoryPreset(preset)
        }
        if let spatialAU = spatial?.auAudioUnit as? CodaSpatialAUAudioUnit {
            spatialAU.snapshot = Self.isEnabled ? StudioDSPSnapshot(
                stereoWidth: Float(defaults.object(forKey: "eq.stereoWidth") as? Double ?? 1),
                spatialMode: AudioSpatialMode(rawValue: defaults.string(forKey: "eq.spatialMode") ?? "off") ?? .off,
                spatialDepth: Float(defaults.double(forKey: "eq.spatialDepth")),
                bassPunch: Float(defaults.double(forKey: "eq.bassPunch")),
                detailExciter: Float(defaults.double(forKey: "eq.exciter")),
                tubeWarmth: Float(defaults.double(forKey: "eq.tubeWarmth")),
                transientClarity: Float(defaults.double(forKey: "eq.transientClarity")),
                softLimiterEnabled: true
            ) : .identity
        }
        if let dynamics {
            let mode = Self.isEnabled ? (defaults.string(forKey: "eq.dynamicsMode") ?? "off") : "off"
            dynamics.bypass = mode == "off"
            if mode != "off" {
                let threshold: Float, headRoom: Float, attack: Float, release: Float, gain: Float
                switch mode {
                case "night": (threshold, headRoom, attack, release, gain) = (-28, 4, 0.005, 0.18, 3.5)
                case "punch": (threshold, headRoom, attack, release, gain) = (-14, 8, 0.015, 0.08, 1.5)
                default: (threshold, headRoom, attack, release, gain) = (-20, 6, 0.008, 0.14, 2.0)
                }
                let au = dynamics.audioUnit
                AudioUnitSetParameter(au, kDynamicsProcessorParam_Threshold, kAudioUnitScope_Global, 0, threshold, 0)
                AudioUnitSetParameter(au, kDynamicsProcessorParam_HeadRoom, kAudioUnitScope_Global, 0, headRoom, 0)
                AudioUnitSetParameter(au, kDynamicsProcessorParam_AttackTime, kAudioUnitScope_Global, 0, attack, 0)
                AudioUnitSetParameter(au, kDynamicsProcessorParam_ReleaseTime, kAudioUnitScope_Global, 0, release, 0)
                AudioUnitSetParameter(au, kDynamicsProcessorParam_OverallGain, kAudioUnitScope_Global, 0, gain, 0)
            }
        }
    }
}

/// Spatial modes from mihua17/Coda Studio DSP (stored keys).
enum AudioSpatialMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case off, wideStage, surround3D, orbital8D, cinemaWide
    var id: String { rawValue }
}
