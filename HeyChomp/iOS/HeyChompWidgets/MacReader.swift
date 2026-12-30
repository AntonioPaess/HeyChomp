import CloudKit
import Foundation

/// Busca no iCloud da pessoa o último recado do Mac: um único item, só de leitura.
enum MacReader {
    /// O que o último widget leu. Vários widgets acordam juntos, e um pedido basta para todos.
    private struct Kept: Codable { var mac: String; var at: Date; var news: MacGlance? }
    private static let file = JSONFile<Kept>("recado-do-mac", shared: true)

    /// O resumo do app com a notícia mais nova que der para ler. Sem rede ou sem conta, fica o que o app deixou.
    static func snapshot() async -> TeamSnapshot? {
        let saved = JSONFile<TeamSnapshot>("resumo", shared: true).load()
        guard let saved, let mac = saved.macLink else { try? file.delete(); return saved }
        let kept = file.load().flatMap { $0.mac == mac ? $0 : nil }
        if let kept, Date.now.timeIntervalSince(kept.at) < 60 { return saved.hearing(kept.news) }
        let news = await fetch(mac) ?? kept?.news
        try? file.save(Kept(mac: mac, at: .now, news: news))
        return saved.hearing(news)
    }

    /// O iOS dá uma cota de atualizações por dia: só pede com frequência enquanto alguém trabalha.
    static func pause(_ snapshot: TeamSnapshot?) -> TimeInterval {
        guard snapshot?.macLink != nil else { return 3600 }
        return (snapshot?.working ?? []).isEmpty ? 1800 : 900
    }

    private static func fetch(_ mac: String) async -> MacGlance? {
        // No simulador não há iCloud, e o CloudKit derrubaria o widget.
        #if targetEnvironment(simulator)
        return nil
        #else
        let settings = CKOperation.Configuration()
        settings.timeoutIntervalForRequest = 8; settings.timeoutIntervalForResource = 10; settings.qualityOfService = .userInitiated
        let id = CKRecord.ID(recordName: MacGlance.item(mac), zoneID: CKRecordZone.ID(zoneName: "Pedidos"))
        let record = try? await CKContainer(identifier: "iCloud.com.heychomp").privateCloudDatabase.configuredWith(configuration: settings) { try await $0.record(for: id) }
        return (record?.encryptedValues["body"] as? Data).flatMap { try? JSONDecoder().decode(MacGlance.self, from: $0) }
        #endif
    }
}
