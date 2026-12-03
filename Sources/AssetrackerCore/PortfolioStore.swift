import Foundation
import Observation

@MainActor
@Observable
public final class PortfolioStore {
    public private(set) var holdings: [Holding] = []
    public var lastError: String?
    private let fileURL: URL

    public init(fileURL: URL = PortfolioStore.defaultURL) {
        self.fileURL = fileURL
        load()
    }

    public nonisolated static var defaultURL: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appending(path: "Assetracker")
        // The app used to be called "AsseTracker". On case-insensitive volumes both names resolve to
        // the same folder; on case-sensitive ones, move the old folder over once.
        let legacy = base.appending(path: "AsseTracker")
        if !fm.fileExists(atPath: dir.path), fm.fileExists(atPath: legacy.path) {
            try? fm.moveItem(at: legacy, to: dir)
        }
        return dir.appending(path: "portfolio.json")
    }

    public func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        do {
            holdings = try Self.decoder.decode([Holding].self, from: data)
        } catch {
            lastError = "Failed to load portfolio: \(error.localizedDescription)"
        }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Self.encoder.encode(holdings).write(to: fileURL, options: .atomic)
        } catch {
            lastError = "Failed to save portfolio: \(error.localizedDescription)"
        }
    }

    /// Adds a lot to an existing holding with the same symbol, or creates a new holding.
    @discardableResult
    public func addHolding(code: String, market: Market, name: String = "", lot: Lot) -> Holding.ID {
        if let i = holdings.firstIndex(where: { $0.code == code && $0.market == market }) {
            holdings[i].lots.append(lot)
            save()
            return holdings[i].id
        }
        let h = Holding(code: code, market: market, name: name, lots: [lot])
        holdings.append(h)
        save()
        return h.id
    }

    public func addLot(_ lot: Lot, to id: Holding.ID) {
        guard let i = holdings.firstIndex(where: { $0.id == id }) else { return }
        holdings[i].lots.append(lot)
        save()
    }

    /// Replaces the lot with the same id.
    public func updateLot(_ lot: Lot, in id: Holding.ID) {
        guard let i = holdings.firstIndex(where: { $0.id == id }),
              let j = holdings[i].lots.firstIndex(where: { $0.id == lot.id }) else { return }
        holdings[i].lots[j] = lot
        save()
    }

    public func removeLot(_ lotID: Lot.ID, from id: Holding.ID) {
        guard let i = holdings.firstIndex(where: { $0.id == id }) else { return }
        holdings[i].lots.removeAll { $0.id == lotID }
        save()
    }

    public func removeHolding(_ id: Holding.ID) {
        holdings.removeAll { $0.id == id }
        save()
    }

    public func setName(_ name: String, for id: Holding.ID) {
        guard let i = holdings.firstIndex(where: { $0.id == id }), holdings[i].name != name else { return }
        holdings[i].name = name
        save()
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        return d
    }()
}
