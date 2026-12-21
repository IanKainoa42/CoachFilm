import StoreKit
import SwiftUI
import UIKit

/// Presents Apple's in-app App Store product sheet when possible; otherwise opens the product URL.
@MainActor
final class AppStoreProductOpener: NSObject, SKStoreProductViewControllerDelegate {
    static let shared = AppStoreProductOpener()

    private var pendingFallbackURL: URL?

    func openProduct(appStoreID: Int, fallbackURL: URL) {
        pendingFallbackURL = fallbackURL

        guard let presenter = Self.topPresenterViewController() else {
            openFallback()
            return
        }

        let storeVC = SKStoreProductViewController()
        storeVC.delegate = self

        let parameters: [String: Any] = [
            SKStoreProductParameterITunesItemIdentifier: NSNumber(value: appStoreID)
        ]
        storeVC.loadProduct(withParameters: parameters) { [weak self] loaded, _ in
            Task { @MainActor in
                guard let self else { return }
                if loaded {
                    presenter.present(storeVC, animated: true)
                } else {
                    self.openFallback()
                }
            }
        }
    }

    func productViewControllerDidFinish(_ viewController: SKStoreProductViewController) {
        viewController.dismiss(animated: true)
        pendingFallbackURL = nil
    }

    private func openFallback() {
        guard let url = pendingFallbackURL else { return }
        pendingFallbackURL = nil
        UIApplication.shared.open(url)
    }

    private static func topPresenterViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow),
              var presenter = window.rootViewController else {
            return nil
        }
        while let presented = presenter.presentedViewController {
            presenter = presented
        }
        return presenter
    }
}

enum IanRichardsonApps {
    static let developerPageURL = URL(string: "https://apps.apple.com/developer/id1864051409")!

    struct Listing: Identifiable {
        let id: String
        let name: String
        let subtitle: String
        let systemImage: String
        /// When set, opens `SKStoreProductViewController` in-app.
        let appStoreID: Int?
        let storeURL: URL

        var usesInAppStoreSheet: Bool { appStoreID != nil }
    }

    /// Featured first; additional titles link to the developer page until individual IDs are wired in.
    static let listings: [Listing] = [
        Listing(
            id: "stuntscope",
            name: "StuntScope",
            subtitle: "Record a pass, then replay the moment you stop — built for quick stunt and tumbling review.",
            systemImage: "video.badge.waveform",
            appStoreID: 6823235453,
            storeURL: URL(string: "https://apps.apple.com/app/id6823235453")!
        ),
        Listing(
            id: "formationflow",
            name: "FormationFlow",
            subtitle: "Design and share formations.",
            systemImage: "person.3.sequence",
            appStoreID: nil,
            storeURL: developerPageURL
        ),
        Listing(
            id: "hitrate",
            name: "HitRate",
            subtitle: "Track hits and consistency.",
            systemImage: "target",
            appStoreID: nil,
            storeURL: developerPageURL
        ),
        Listing(
            id: "coachcard",
            name: "CoachCard",
            subtitle: "Digital coach cards on the go.",
            systemImage: "creditcard",
            appStoreID: nil,
            storeURL: developerPageURL
        ),
        Listing(
            id: "practicemix",
            name: "PracticeMix",
            subtitle: "Build practice playlists.",
            systemImage: "music.note.list",
            appStoreID: nil,
            storeURL: developerPageURL
        ),
    ]

    static var stuntScope: Listing { listings[0] }

    static func open(_ listing: Listing) {
        if let appStoreID = listing.appStoreID {
            AppStoreProductOpener.shared.openProduct(appStoreID: appStoreID, fallbackURL: listing.storeURL)
        } else {
            UIApplication.shared.open(listing.storeURL)
        }
    }

    static func openDeveloperPage() {
        UIApplication.shared.open(developerPageURL)
    }
}