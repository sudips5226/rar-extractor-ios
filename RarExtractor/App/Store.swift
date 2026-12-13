import Foundation
import Observation
import StoreKit

/// In-app purchases: an optional tip jar and a one-time "Pro" unlock.
///
/// Everything in the app stays free while `paywallEnabled` is false (the default).
/// To charge for Pro later: create the products below in App Store Connect,
/// set `paywallEnabled = true`, and check `Store.shared.isPro` where needed.
@MainActor
@Observable
final class Store {
    static let shared = Store()

    /// Master switch. Off = no feature is locked and the Pro screen is hidden.
    static let paywallEnabled = false

    static let tipIDs = ["tip.small", "tip.medium", "tip.large"].map(prefixed)
    static let proID = prefixed("pro.unlock")

    private static func prefixed(_ id: String) -> String {
        (Bundle.main.bundleIdentifier ?? "com.example.RarExtractor") + "." + id
    }

    var tips: [Product] = []
    var pro: Product?
    var ownsPro = false
    var isLoading = false
    var lastMessage: String?

    /// True when Pro features should be available.
    var isPro: Bool { !Self.paywallEnabled || ownsPro }

    @ObservationIgnored private var updates: Task<Void, Never>?

    private init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
                    await transaction.finish()
                    await self?.refreshEntitlements()
                }
            }
        }
    }

    func load() async {
        guard tips.isEmpty, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let products = try await Product.products(for: Self.tipIDs + [Self.proID])
            tips = products.filter { Self.tipIDs.contains($0.id) }.sorted { $0.price < $1.price }
            pro = products.first { $0.id == Self.proID }
        } catch {
            tips = []
        }
        await refreshEntitlements()
    }

    func refreshEntitlements() async {
        var owns = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.productID == Self.proID,
               transaction.revocationDate == nil {
                owns = true
            }
        }
        ownsPro = owns
    }

    func buy(_ product: Product) async {
        do {
            switch try await product.purchase() {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                    await refreshEntitlements()
                    lastMessage = Self.tipIDs.contains(product.id)
                        ? String(localized: "Thank you for your support! ❤️")
                        : String(localized: "Pro unlocked. Thank you!")
                }
            case .userCancelled, .pending:
                break
            @unknown default:
                break
            }
        } catch {
            lastMessage = error.localizedDescription
        }
    }

    func restore() async {
        try? await AppStore.sync()
        await refreshEntitlements()
        lastMessage = ownsPro ? String(localized: "Pro restored.") : String(localized: "No previous purchase found.")
    }
}
