import AVFoundation
import Combine
import SwiftUI

@MainActor
final class PlayerViewModel: ObservableObject {
    @Published private(set) var isPlaying: Bool = false
    @Published var currentTime: Double = 0
    @Published private(set) var duration: Double = 0

    let player: AVPlayer = AVPlayer()

    private var timeObserverToken: Any?
    private var statusObserver: NSKeyValueObservation?
    private var rateObserver: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?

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

    func loadVideo(url: URL) {
        let item = AVPlayerItem(url: url)
        observeItem(item)
        currentTime = 0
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
        }
    }

    func seek(to seconds: Double) {
        let clamped = max(0, min(seconds, duration))
        let time = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                self?.currentTime = clamped
            }
        }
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
        let interval = CMTime(seconds: 0.1, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self else { return }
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
                guard item.status == .readyToPlay else { return }
                let seconds = item.duration.seconds
                self?.duration = seconds.isFinite ? seconds : 0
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
