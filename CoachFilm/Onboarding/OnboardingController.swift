import Foundation
import SwiftUI

@MainActor
final class OnboardingController: ObservableObject {
    static let defaultsKey = "onboarding.seen"

    @Published private(set) var activeMark: CoachMark?
    @Published private(set) var seenIDs: Set<String>

    private var queue: [CoachMark] = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.stringArray(forKey: Self.defaultsKey) ?? []
        self.seenIDs = Set(stored)
    }

    /// Request a coach mark. If unseen and nothing else active, fires immediately.
    /// Otherwise queues. Already-seen marks are dropped.
    func request(_ mark: CoachMark) {
        guard !seenIDs.contains(mark.id) else { return }
        guard !queue.contains(where: { $0 == mark }) else { return }
        guard activeMark != mark else { return }

        if activeMark == nil {
            activeMark = mark
        } else {
            queue.append(mark)
        }
    }

    /// Dismiss the current mark, persist it as seen, then advance the queue.
    func dismiss() {
        guard let current = activeMark else { return }
        seenIDs.insert(current.id)
        persist()
        activeMark = nil

        if !queue.isEmpty {
            let next = queue.removeFirst()
            // Small visual gap so marks don't feel stacked.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self else { return }
                if self.activeMark == nil { self.activeMark = next }
            }
        }
    }

    /// Force-cancel the active mark without marking it seen (e.g. rotation).
    /// The mark may re-arm next session.
    func cancelActiveWithoutPersisting() {
        activeMark = nil
        queue.removeAll()
    }

    /// Mark every coach mark as seen and clear any pending/active marks.
    /// Called when the first-launch `IntroView` completes or is skipped — the
    /// intro covers the same ground, so the per-control coach marks should not
    /// fire on top of it afterward.
    func markAllSeen() {
        seenIDs.formUnion(CoachMark.allCases.map(\.id))
        queue.removeAll()
        activeMark = nil
        persist()
    }

    /// Wipe all seen flags so every mark can re-fire.
    func resetAll() {
        seenIDs.removeAll()
        queue.removeAll()
        activeMark = nil
        persist()
    }

    func hasSeen(_ mark: CoachMark) -> Bool {
        seenIDs.contains(mark.id)
    }

    private func persist() {
        defaults.set(Array(seenIDs), forKey: Self.defaultsKey)
    }
}
