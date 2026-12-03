import Foundation
import Observation

@MainActor
@Observable
public final class PortfolioStore {
    public private(set) var holdings: [Holding] = []
    public var lastError: String?
    private let fileURL: URL
    /// False while the file on disk couldn't be read; saving then would overwrite it with an empty portfolio.
    private var canSave = true

    /// Version written to and required in `portfolio.json`. See docs/PORTFOLIO_FORMAT.md.
    public nonisolated static let formatVersion = 2

    private struct PortfolioFile: Codable {
        var version: Int
        var holdings: [Holding]
    }
    private struct VersionProbe: Decodable { var version: Int? }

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
            let version = (try? Self.decoder.decode(VersionProbe.self, from: data))?.version
            guard version == Self.formatVersion else {
                canSave = false
                lastError = "Failed to load portfolio: unsupported format version \(version.map(String.init) ?? "none")"
                return
            }
            holdings = try Self.decoder.decode(PortfolioFile.self, from: data).holdings
            canSave = true
        } catch {
            canSave = false
            lastError = "Failed to load portfolio: \(error.localizedDescription)"
        }
    }

    private func save() {
        guard canSave else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Self.encoder.encode(PortfolioFile(version: Self.formatVersion, holdings: holdings)).write(to: fileURL, options: .atomic)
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

    public func addPlan(_ plan: DCAPlan, to id: Holding.ID) {
        guard let i = holdings.firstIndex(where: { $0.id == id }) else { return }
        holdings[i].plans.append(plan)
        save()
    }

    /// Replaces the plan with the same id. The stored progress is kept, so edits only affect days not handled yet.
    public func updatePlan(_ plan: DCAPlan, in id: Holding.ID) {
        guard let i = holdings.firstIndex(where: { $0.id == id }),
              let j = holdings[i].plans.firstIndex(where: { $0.id == plan.id }) else { return }
        var plan = plan
        plan.processedThrough = holdings[i].plans[j].processedThrough
        holdings[i].plans[j] = plan
        save()
    }

    /// Removes a plan. Its purchases stay as manual purchases unless `deleteLots` is set.
    public func removePlan(_ planID: DCAPlan.ID, from id: Holding.ID, deleteLots: Bool) {
        guard let i = holdings.firstIndex(where: { $0.id == id }) else { return }
        holdings[i].plans.removeAll { $0.id == planID }
        if deleteLots {
            holdings[i].lots.removeAll { $0.planID == planID }
        } else {
            for j in holdings[i].lots.indices where holdings[i].lots[j].planID == planID {
                holdings[i].lots[j].planID = nil
            }
        }
        save()
    }

    /// Records a plan run: adds its purchases and moves its progress from `from` to `to`. Ignored when the plan's
    /// progress is no longer `from` (another run got there first), so purchases are never added twice.
    public func applyPlanRun(holdingID: Holding.ID, planID: DCAPlan.ID, lots: [Lot], from: String, to: String) {
        guard let i = holdings.firstIndex(where: { $0.id == holdingID }),
              let j = holdings[i].plans.firstIndex(where: { $0.id == planID }),
              holdings[i].plans[j].processedThrough == from else { return }
        holdings[i].lots += lots
        holdings[i].plans[j].processedThrough = to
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
