import AVFoundation
import Combine
import SwiftUI

@MainActor
final class PlayerViewModel: ObservableObject {
    @Published private(set) var isPlaying: Bool = false
    @Published var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var isScrubbing: Bool = false
    @Published var volume: Float = 1.0 {
        didSet { player.volume = volume }
    }
    @Published var isMuted: Bool = false {
        didSet { player.isMuted = isMuted }
    }
    @Published var speed: Float = 1.0 {
        didSet { if isPlaying { player.rate = speed } }
    }

    let player: AVPlayer = AVPlayer()

    private var timeObserverToken: Any?
    private var statusObserver: NSKeyValueObservation?
    private var rateObserver: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?

    // Cancel-pending-seeks state
    private var isSeekInProgress: Bool = false
    private var pendingTarget: CMTime?
    private var pendingPrecise: Bool = false

    private var wasPlayingBeforeScrub: Bool = false

    /// Session-restore playhead, applied once the item is readyToPlay
    /// (seeking earlier would clamp against duration == 0).
    private var pendingRestoreTime: Double?

    init() {
        addPeriodicTimeObserver()
        observeRate()
    }

    deinit {
        if let token = timeObserverToken {
            player.removeTimeObserver(token)
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
    }

    func loadSampleVideo() {
        guard let url = Bundle.main.url(forResource: "sample", withExtension: "mp4") else {
            print("[PlayerViewModel] sample.mp4 not found in bundle")
            return
        }
        loadVideo(url: url)
    }

    func loadVideo(url: URL, restoringTo restoreTime: Double? = nil) {
        let item = AVPlayerItem(url: url)
        pendingRestoreTime = restoreTime
        observeItem(item)
        currentTime = restoreTime ?? 0
        duration = 0
        player.replaceCurrentItem(with: item)
    }

    func togglePlayPause() {
        if isPlaying {
            player.pause()
        } else {
            if currentTime >= duration && duration > 0 {
                seek(to: 0)
            }
            player.play()
            player.rate = speed
        }
    }

    func seek(to seconds: Double) {
        seekSmoothly(to: seconds, precise: true)
    }

    /// Smooth seek using the cancel-pending-seeks pattern.
    /// `precise == false` uses a tight tolerance (~one frame at 30fps) so the
    /// displayed frame visibly tracks the drag instead of latching to keyframes.
    /// `precise == true` snaps to the exact frame (use on drag end).
    func seekSmoothly(to seconds: Double, precise: Bool) {
        let clamped = max(0, min(seconds, max(duration, 0)))
        let target = CMTime(seconds: clamped, preferredTimescale: 600)
        currentTime = clamped

        pendingTarget = target
        if precise { pendingPrecise = true }

        if !isSeekInProgress {
            runNextSeek()
        }
    }

    private func runNextSeek() {
        guard let target = pendingTarget else { return }
        let precise = pendingPrecise
        pendingTarget = nil
        pendingPrecise = false
        isSeekInProgress = true

        let tolerance: CMTime = precise ? .zero : CMTime(value: 1, timescale: 30)
        player.seek(to: target, toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isSeekInProgress = false
                if self.pendingTarget != nil {
                    self.runNextSeek()
                }
            }
        }
    }

    func beginScrubbing() {
        guard !isScrubbing else { return }
        isScrubbing = true
        wasPlayingBeforeScrub = isPlaying
        if isPlaying { player.pause() }
    }

    func endScrubbing() {
        guard isScrubbing else { return }
        isScrubbing = false
        if wasPlayingBeforeScrub {
            player.play()
            player.rate = speed
        }
        wasPlayingBeforeScrub = false
    }

    func stepForward() {
        guard let item = player.currentItem else { return }
        if isPlaying { player.pause() }
        item.step(byCount: 1)
    }

    func stepBackward() {
        guard let item = player.currentItem else { return }
        if isPlaying { player.pause() }
        item.step(byCount: -1)
    }

    private func addPeriodicTimeObserver() {
        // ~30Hz so the playhead tracks smoothly during playback instead of
        // jumping in visible 100ms steps.
        let interval = CMTime(value: 1, timescale: 30)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self else { return }
            // Don't fight the user during a scrub
            if self.isScrubbing || self.isSeekInProgress { return }
            self.currentTime = time.seconds.isFinite ? time.seconds : 0
        }
    }

    private func observeRate() {
        rateObserver = player.observe(\.rate, options: [.new]) { [weak self] player, _ in
            Task { @MainActor in
                self?.isPlaying = player.rate != 0
            }
        }
    }

    private func observeItem(_ item: AVPlayerItem) {
        statusObserver = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self, item.status == .readyToPlay else { return }
                let seconds = item.duration.seconds
                self.duration = seconds.isFinite ? seconds : 0
                if let t = self.pendingRestoreTime {
                    self.pendingRestoreTime = nil
                    self.seek(to: t)
                }
            }
        }

        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isPlaying = false
            }
        }
    }
}
