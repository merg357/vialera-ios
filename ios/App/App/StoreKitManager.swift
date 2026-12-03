import Foundation
import StoreKit

/// StoreKit 2 counterpart of the Android shell's Billing.java (Play Billing).
/// Products: pro_monthly ($0.99/mo) + pro_yearly ($9.99/yr), auto-renewable
/// subscriptions. State is reported through the exact `__onBilling` JSON
/// contract the web core already consumes:
///   {"status": ..., "owned": [...], "products": {"<id>": {"price": "..."}}, "debug": "..."}
/// status mirrors the Android values: unknown / connecting / ready / unavailable.
/// Every entry point is guarded — billing can never crash the tracker, and any
/// failure degrades to the honest "unavailable" state, exactly like Billing.java.
final class StoreKitManager {
    static let productIDs = ["pro_monthly", "pro_yearly"]

    /// Called on the main queue with the state JSON string whenever it changes.
    var onState: ((String) -> Void)?
    /// Called on the main queue for user-visible billing messages (Android: Toast).
    var onToast: ((String) -> Void)?

    private(set) var status = "unknown"
    private var debug = ""
    private var products: [String: Product] = [:]
    private var prices: [String: String] = [:]
    private var owned: Set<String> = []
    private var updatesTask: Task<Void, Never>?

    init() {
        // Listen for transactions (renewals, Ask-to-Buy approvals, refunds)
        // for the life of the app, like Play's PurchasesUpdatedListener.
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                if case .verified(let tx) = result {
                    await tx.finish()
                }
                await self.refreshEntitlements(push: true)
            }
        }
    }

    deinit { updatesTask?.cancel() }

    func stateJSON() -> String {
        let obj: [String: Any] = [
            "status": status,
            "owned": StoreKitManager.productIDs.filter { owned.contains($0) },
            "products": prices.mapValues { ["price": $0] },
            "debug": debug
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: obj),
              let s = String(data: data, encoding: .utf8) else {
            return "{\"status\":\"unavailable\",\"owned\":[],\"products\":{},\"debug\":\"json\"}"
        }
        return s
    }

    private func push() {
        let s = stateJSON()
        DispatchQueue.main.async { [weak self] in self?.onState?(s) }
    }

    /// Connect + load products + re-query entitlements (Android: refresh()).
    func refresh() {
        status = "connecting"
        push()
        Task { [weak self] in
            guard let self else { return }
            do {
                let loaded = try await Product.products(for: StoreKitManager.productIDs)
                self.products = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
                self.prices = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0.displayPrice) })
                if loaded.isEmpty {
                    self.status = "unavailable"
                    self.debug = "products-not-found"
                } else {
                    self.status = "ready"
                    self.debug = ""
                }
            } catch {
                self.status = "unavailable"
                self.debug = "pd-ex"
            }
            self.push()
            await self.refreshEntitlements(push: true)
        }
    }

    private func refreshEntitlements(push shouldPush: Bool) async {
        var current: Set<String> = []
        for await result in Transaction.currentEntitlements {
            guard case .verified(let tx) = result else { continue }
            guard StoreKitManager.productIDs.contains(tx.productID) else { continue }
            if tx.revocationDate != nil { continue }
            if let exp = tx.expirationDate, exp <= Date() { continue }
            current.insert(tx.productID)
        }
        owned = current
        if shouldPush { self.push() }
    }

    /// Launch the purchase flow (Android: buy()).
    func buy(_ productID: String) {
        guard StoreKitManager.productIDs.contains(productID) else { return }
        if owned.contains(productID) { push(); return }
        guard let product = products[productID] else {
            refresh()
            onToast?("Connecting to the App Store…")
            return
        }
        Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await product.purchase()
                switch result {
                case .success(let verification):
                    if case .verified(let tx) = verification {
                        let wasOwned = self.owned.contains(productID)
                        await tx.finish()
                        await self.refreshEntitlements(push: false)
                        if !wasOwned && self.owned.contains(productID) {
                            self.onToast?("Vialera Pro is active — thank you!")
                        }
                    } else {
                        self.debug = "unverified"
                    }
                case .userCancelled:
                    self.debug = "canceled"
                case .pending:
                    self.debug = "pending"
                @unknown default:
                    self.debug = "purchase-unknown"
                }
            } catch {
                self.status = self.products.isEmpty ? "unavailable" : self.status
                self.debug = "buy-ex"
            }
            self.push()
        }
    }
}
