import CryptoKit
import AppKit
import Foundation

// 仅导出单人战斗的模型输入和模拟分布，不包含玩家名、时间、原始日志或实际战果。
enum CombatTrainingExport {
    private struct Sample: Encodable {
        let version = 1
        let game: String
        let turn: Int
        let cap: Int
        let heroes: [String]
        let health: [Int]
        let tiers: [Int]
        let mine: [BGUnit]
        let theirs: [BGUnit]
        let engine: String
        // 固定顺序：胜、平、负。保留次数，让训练端识别样本量不足的局面。
        let counts: [Int]
    }

    @MainActor static func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "combat.jsonl"
        guard panel.runModal() == .OK, let file = panel.url else { return }
        let games = BGStore.shared.games
        Task {
            do {
                let count = try await Task.detached(priority: .utility) {
                    try write(games, to: file)
                }.value
                let alert = NSAlert()
                alert.messageText = count == 0
                    ? "没有符合条件的样本，原文件未改动"
                    : "已导出 \(count) 条战棋战斗样本"
                alert.informativeText = "仅使用已结束的单人战绩及至少 100 次的 Firestone 引擎模拟。"
                alert.runModal()
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    private static func write(_ games: [BGGame], to file: URL) throws -> Int {
        let encoder = JSONEncoder()
        var output = Data()
        var count = 0
        // 重连后只取合并后的记录，避免同一战斗分落训练集和验证集。
        let merged = Set(games.flatMap { g in (g.segments ?? []).filter { $0 != g.id } })
        for game in games where game.ended && !game.duos && !merged.contains(game.id) {
            // 使用稳定分组号，避免在数据中暴露日志目录名或开局时间。
            let key = Data(SHA256.hash(data: Data(game.id.utf8))).base64EncodedString()
            for r in game.rounds {
                guard let f = r.forecast, f.engine.hasPrefix("Firestone "), f.count >= 100,
                      r.id > 0, game.me > 0, r.rival > 0, game.me != r.rival,
                      (1...7).contains(r.mine.count), (1...7).contains(r.theirs.count),
                      let me = r.players.first(where: { $0.id == game.me }),
                      let rival = r.players.first(where: { $0.id == r.rival })
                else { continue }
                let sample = Sample(game: key, turn: r.id, cap: r.cap,
                    heroes: [me.hero, rival.hero], health: [me.health, rival.health],
                    tiers: [me.tier, rival.tier], mine: r.mine, theirs: r.theirs,
                    engine: f.engine, counts: [f.wins, f.ties, f.losses])
                output.append(try encoder.encode(sample))
                output.append(10)
                count += 1
            }
        }
        if count > 0 { try output.write(to: file, options: .atomic) }
        return count
    }
}
