import Foundation
import Observation
import StoreKit

/// In-app purchases: a one-time "Pro" unlock, a free 7-day Pro trial, and an optional tip jar.
///
/// Extracting archives is always free. Pro-only actions check `Store.shared.isPro` first;
/// it's true while the trial runs or after buying Pro.
///
/// The trial follows App Store Review Guideline 3.1.1: it is a free non-consumable
/// ("7-day Trial"), and the trial screen states its length, what locks afterwards and the Pro price
/// before it starts. Because it is a purchase tied to the Apple ID, reinstalling doesn't restart it.
@MainActor
@Observable
final class Store {
    static let shared = Store()

    /// Master switch. Off = no feature is locked and the Pro screen is hidden.
    static let paywallEnabled = true

    /// Shows the tip jar in About. Off for launch: no tip products exist in App Store Connect yet.
    /// To turn on, create the three tip products (see docs/Release.md) and set this to true.
    static let tipsEnabled = false

    /// How long the free trial lasts.
    static let trialLength: TimeInterval = 7 * 24 * 60 * 60
    static let trialDays = 7

    static let tipIDs = ["tip.small", "tip.medium", "tip.large"].map(prefixed)
    static let proID = prefixed("pro.unlock")
    static let trialID = prefixed("pro.trial")

    private static func prefixed(_ id: String) -> String {
        (Bundle.main.bundleIdentifier ?? "app.unboxr") + "." + id
    }

    var tips: [Product] = []
    var pro: Product?
    var trial: Product?
    /// Products only need fetching once per launch (tips may not exist, so don't use them as the check).
    private var hasLoadedProducts = false
    var ownsPro = false
    /// When the free trial started (nil = never started).
    var trialStart: Date?
    var isLoading = false
    var lastMessage: String?

    /// True when Pro features should be available: bought, or inside the trial.
    var isPro: Bool {
        if isTestBuild && previewAsFreeUser { return false }
        return !Self.paywallEnabled || ownsPro || isTrialActive || Self.screenshotPro
    }

    /// TestFlight or Xcode build (StoreKit sandbox). Never true for App Store downloads.
    var isTestBuild = false

    /// TestFlight only: act as if Pro wasn't bought, to check the Pro locks after a sandbox
    /// purchase (which can't be undone). Ignored in App Store builds.
    var previewAsFreeUser = UserDefaults.standard.bool(forKey: "previewAsFreeUser") {
        didSet { UserDefaults.standard.set(previewAsFreeUser, forKey: "previewAsFreeUser") }
    }

    /// What the toolbar badge shows.
    enum Badge { case upgrade, trial(daysLeft: Int), pro }

    var badge: Badge {
        if !isPro { return .upgrade }
        if ownsPro || !Self.paywallEnabled || Self.screenshotPro { return .pro }
        return .trial(daysLeft: trialDaysLeft)
    }

    #if DEBUG
    /// Automated simulator screenshots (launch argument -screenshotPro YES) show Pro features.
    private static let screenshotPro = UserDefaults.standard.bool(forKey: "screenshotPro")
    #else
    private static let screenshotPro = false
    #endif

    #if DEBUG
    /// The simulator can't reach the App Store, so the Pro screen picture for App Review gets the
    /// price as a launch argument (-screenshotPrice ₹199). Not in release builds.
    private static let screenshotPrice = UserDefaults.standard.string(forKey: "screenshotPrice")
    #else
    private static let screenshotPrice: String? = nil
    #endif

    /// Pro's price as the App Store shows it, or nil while it isn't loaded.
    var proPrice: String? { pro?.displayPrice ?? Self.screenshotPrice }
    /// The free trial can be started from the Pro screen.
    var canOfferTrial: Bool { trial != nil || Self.screenshotPrice != nil }

    var isTrialActive: Bool {
        guard let trialStart else { return false }
        return Date() < trialStart.addingTimeInterval(Self.trialLength)
    }

    /// The trial was used and has run out.
    var trialEnded: Bool { trialStart != nil && !isTrialActive }

    /// Whole days left in the trial (at least 1 while it's running).
    var trialDaysLeft: Int {
        guard let trialStart, isTrialActive else { return 0 }
        let left = trialStart.addingTimeInterval(Self.trialLength).timeIntervalSinceNow
        return max(1, Int((left / 86_400).rounded(.up)))
    }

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
        await checkEnvironment()
        guard !hasLoadedProducts, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let products = try await Product.products(for: Self.tipIDs + [Self.proID, Self.trialID])
            tips = products.filter { Self.tipIDs.contains($0.id) }.sorted { $0.price < $1.price }
            pro = products.first { $0.id == Self.proID }
            trial = products.first { $0.id == Self.trialID }
            hasLoadedProducts = !products.isEmpty
        } catch {
            tips = []
        }
        await refreshEntitlements()
    }

    /// Works out once whether this is a TestFlight / Xcode build.
    @ObservationIgnored private var checkedEnvironment = false
    private func checkEnvironment() async {
        guard !checkedEnvironment else { return }
        checkedEnvironment = true
        #if DEBUG
        isTestBuild = true
        #else
        if case .verified(let transaction)? = try? await AppTransaction.shared {
            isTestBuild = transaction.environment != .production
        }
        #endif
    }

    func refreshEntitlements() async {
        var owns = false
        var started: Date?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, transaction.revocationDate == nil else { continue }
            if transaction.productID == Self.proID { owns = true }
            if transaction.productID == Self.trialID { started = transaction.originalPurchaseDate }
        }
        ownsPro = owns
        trialStart = started
        // Let the share extension know, since it can't check purchases itself.
        SharedProStatus.save(unlocked: !Self.paywallEnabled || owns, trialStart: started)
    }

    func buy(_ product: Product) async {
        do {
            switch try await product.purchase() {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                    await refreshEntitlements()
                    if Self.tipIDs.contains(product.id) {
                        lastMessage = String(localized: "Thank you for your support! ❤️")
                    } else if product.id == Self.trialID {
                        lastMessage = String(localized: "Your 7-day Pro trial has started.")
                    } else {
                        lastMessage = String(localized: "Pro unlocked. Thank you!")
                    }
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
        if ownsPro {
            lastMessage = String(localized: "Pro restored.")
        } else if isTrialActive {
            lastMessage = String(localized: "Your Pro trial is active.")
        } else {
            lastMessage = String(localized: "No previous purchase found.")
        }
    }
}
