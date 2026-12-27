// App Store: purchases and asking for a rating. Matches Shop in src/system.ts.

import Foundation
import StoreKit
#if os(iOS)
import UIKit
#endif

final class Till {
  static let shared = Till()
  private var heard: ((String) -> Void)?
  private var goods: [String: Product] = [:]
  private var watching: Task<Void, Never>?

  #if DRIVER
  // Tests never really buy: the most expensive item gets cancelled, the middle one fails, the cheapest succeeds at once
  private(set) var reviews = 0
  private var past: [String] = []
  private let real = ProcessInfo.processInfo.environment["SHOP"] == "real"
  func products(_ ids: [String], _ done: @escaping (String?, String) -> Void) {
    if real { return load(ids, done) }
    let all = [("3", "Big Tip", 9.99), ("1", "Small Tip", 0.99), ("2", "Medium Tip", 4.99)].map { n, name, amount in
      ["id": "com.monk_studio.jellyfin_music.donation_\(n)", "name": name, "detail": "\(name) for the developer", "price": "$\(amount)", "amount": amount] as [String: Any]
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { done(json(all), "") }
  }
  func buy(_ id: String, _ done: @escaping (String?, String) -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
      if id.hasSuffix("3") { return done("cancelled", "") }
      if id.hasSuffix("2") { return done(nil, "Card declined") }
      past.append(id)
      done("bought", "")
    }
  }
  func bought(_ done: @escaping ([String]) -> Void) { DispatchQueue.main.async { [past] in done(past) } }
  func listen(_ heard: @escaping (String) -> Void) { self.heard = heard }
  func review() { reviews += 1 }
  /// The kind that goes through only after a while
  func arrive() { heard?("com.monk_studio.jellyfin_music.donation_1") }
  #else
  func products(_ ids: [String], _ done: @escaping (String?, String) -> Void) { load(ids, done) }
  func buy(_ id: String, _ done: @escaping (String?, String) -> Void) {
    Task { @MainActor in
      guard let product = goods[id] else { return done(nil, "unknown product") }
      do {
        switch try await product.purchase() {
        case .success(.verified(let transaction)): await transaction.finish(); done("bought", "")
        case .success(.unverified): done(nil, "unverified")
        case .pending: done("later", "")
        default: done("cancelled", "")
        }
      } catch { done(nil, error.localizedDescription) }
    }
  }
  func bought(_ done: @escaping ([String]) -> Void) {
    Task { @MainActor in
      var ids: [String] = []
      for await case .verified(let transaction) in Transaction.all { ids.append(transaction.productID) }
      done(ids)
    }
  }
  func listen(_ heard: @escaping (String) -> Void) {
    self.heard = heard
    watching?.cancel()
    watching = Task { @MainActor [weak self] in
      for await case .verified(let transaction) in Transaction.updates {
        await transaction.finish()
        self?.heard?(transaction.productID)
      }
    }
  }
  func review() {
    #if os(macOS)
    Task { @MainActor in if NSApp.isActive, let front = NSApp.mainWindow?.contentViewController { AppStore.requestReview(in: front) } }
    #else
    Task { @MainActor in
      let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      if let front = scenes.first(where: { $0.activationState == .foregroundActive }) { AppStore.requestReview(in: front) }
    }
    #endif
  }
  #endif

  private func load(_ ids: [String], _ done: @escaping (String?, String) -> Void) {
    Task { @MainActor in
      do {
        let all = try await Product.products(for: ids)
        for product in all { goods[product.id] = product }
        done(json(all.map { ["id": $0.id, "name": $0.displayName, "detail": $0.description, "price": $0.displayPrice, "amount": NSDecimalNumber(decimal: $0.price).doubleValue] }), "")
      } catch { done(nil, error.localizedDescription) }
    }
  }
}
private func json(_ value: Any) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: value), as: UTF8.self) }
