import Foundation
import Observation
import StoreKit
import SwiftUI

/// The one in-app purchase: "Automatic Sending", a non-consumable bought once.
/// It turns on sending in the background and sending more than the last day of history
@MainActor
@Observable
final class PurchaseStore {
    static let productID = "tech.web_apps.vitalwire.automatic"

    private(set) var product: Product?
    private(set) var isUnlocked = Entitlement.isUnlocked
    /// Why the price could not be shown, when it could not
    private(set) var loadError: String?
    private var updates: Task<Void, Never>?

    init() {
        // Purchases made elsewhere (another device, Ask to Buy, a refund) arrive here
        updates = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                if case .verified(let transaction) = result {
                    await transaction.finish()
                }
                await self?.refreshEntitlement()
            }
        }
        Task { await load() }
    }

    func load() async {
        await refreshEntitlement()
        do {
            product = try await Product.products(for: [Self.productID]).first
            loadError = product == nil ? String(localized: "Couldn't load the product from the App Store.") : nil
        } catch {
            loadError = String(localized: "Couldn't reach the App Store. Open this again where you have a connection.")
        }
    }

    func refreshEntitlement() async {
        var owned = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.productID,
               transaction.revocationDate == nil {
                owned = true
            }
        }
        if owned != Entitlement.isUnlocked {
            Entitlement.isUnlocked = owned
            BackgroundSync.apply()
        }
        isUnlocked = owned
    }

    enum Outcome {
        case purchased
        case cancelled
        /// Waiting for approval, such as Ask to Buy
        case pending
    }

    enum PurchaseError: LocalizedError {
        case notLoaded
        case unverified

        var errorDescription: String? {
            switch self {
            case .notLoaded: return String(localized: "The product hasn't loaded from the App Store yet.")
            case .unverified: return String(localized: "Couldn't verify the purchase.")
            }
        }
    }

    func purchase() async throws -> Outcome {
        guard let product else { throw PurchaseError.notLoaded }
        switch try await product.purchase() {
        case .success(let verification):
            guard case .verified(let transaction) = verification else { throw PurchaseError.unverified }
            await transaction.finish()
            await refreshEntitlement()
            return .purchased
        case .userCancelled:
            return .cancelled
        case .pending:
            return .pending
        @unknown default:
            return .cancelled
        }
    }

    func restore() async throws {
        try await AppStore.sync()
        await refreshEntitlement()
    }
}

/// Explains what the purchase adds and sells it. Put it in a NavigationStack when it is a sheet
struct UnlockView: View {
    @Environment(PurchaseStore.self) private var purchases
    @Environment(\.dismiss) private var dismiss
    /// Shown as a sheet (with a close button), rather than pushed from the home screen
    var showsClose = false
    @State private var working = false
    @State private var message: String?

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.tint)
                    Text("Automatic Sending")
                        .font(.title2.bold())
                    Text("The free version sends when you open the app or tap Send Now, and sends the last day. Buy once to send in the background as Health updates, and to send up to 90 days of history.")
                    Text("iOS keeps Health data locked while your iPhone is locked, so data recorded then is sent after you unlock it.")
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }

            Section {
                if purchases.isUnlocked {
                    Label("Purchased. Vitalwire sends automatically.", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                } else {
                    Button {
                        Task { await buy() }
                    } label: {
                        HStack {
                            Group {
                                if let product = purchases.product {
                                    Text("Buy for \(product.displayPrice)")
                                } else {
                                    Text("Buy")
                                }
                            }
                            .bold()
                            Spacer()
                            if working { ProgressView() }
                        }
                    }
                    .disabled(working || purchases.product == nil)
                }
                Button("Restore Purchases") {
                    Task { await restore() }
                }
                .disabled(working)
            } footer: {
                Text("This is a one-time purchase with no subscription. On your other devices with the same Apple ID, tap Restore Purchases.")
            }

            if let text = message ?? (purchases.isUnlocked ? nil : purchases.loadError) {
                Section {
                    Text(text)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Automatic Sending")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsClose {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .task {
            if purchases.product == nil { await purchases.load() }
        }
    }

    private func buy() async {
        working = true
        defer { working = false }
        do {
            switch try await purchases.purchase() {
            case .purchased:
                message = nil
                if showsClose { dismiss() }
            case .pending:
                message = String(localized: "Waiting for the purchase to be approved. You can use it once it is.")
            case .cancelled:
                break
            }
        } catch {
            message = error.localizedDescription
        }
    }

    private func restore() async {
        working = true
        defer { working = false }
        do {
            try await purchases.restore()
            message = purchases.isUnlocked ? nil : String(localized: "No purchase was found for this Apple ID.")
        } catch {
            message = String(localized: "Couldn't restore. Try again where you have a connection.")
        }
    }
}
