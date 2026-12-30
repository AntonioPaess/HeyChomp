import AppKit
import Combine
import Foundation

/// As conversas do Mac no iCloud da pessoa: a equipe, os projetos e os bots em particular.
/// Saúde não entra: a fala que a usou, a pergunta dela e a pergunta ainda sem resposta ficam só neste Mac.
@MainActor
final class TalkCloud {
    /// `nil` quando este app não foi assinado com o iCloud.
    static private(set) var shared: TalkCloud?

    let talks: CloudTalks
    private let projects: ProjectsViewModel, chat: LocalChatViewModel
    private var watching: [AnyCancellable] = []
    /// As conversas de antes desta versão não diziam se tinham saúde.
    private let since: Date
    private static let sinceKey = "cloud.talks.since"

    init(talks: CloudTalks, projects: ProjectsViewModel, chat: LocalChatViewModel, defaults: UserDefaults = .standard) {
        self.talks = talks; self.projects = projects; self.chat = chat
        since = defaults.object(forKey: Self.sinceKey) as? Date ?? .now
        defaults.set(since, forKey: Self.sinceKey)
        talks.clean = { SecretRedactor.redact($0) }
        talks.lines = { [weak self] in self?.lines() }
        talks.apply = { [weak self] new, gone in self?.take(new, removing: gone) }
        projects.onClear = { [weak self] groups in self?.talks.forget(Set(groups.map(Self.talk))) }
        chat.onDelete = { [weak self] chats in self?.talks.forget(Set(chats.map(Self.talk))) }
    }

    static func serve(_ cloud: CloudSync, projects: ProjectsViewModel, chat: LocalChatViewModel) {
        guard shared == nil else { return }
        let talks = CloudTalks(store: PrivateCloud(zone: PrivateCloud.talks), url: PersonalData.directory.appendingPathComponent("Projects/conversas.json"))
        let mine = TalkCloud(talks: talks, projects: projects, chat: chat)
        shared = mine
        talks.isOn = { [weak cloud] in cloud?.isOn == true }
        talks.onErased = { [weak cloud] in cloud?.stopErased() }
        mine.watching = [
            projects.$book.map(\.messages).removeDuplicates().dropFirst().sink { [weak talks] _ in talks?.touch() },
            chat.$conversations.dropFirst().sink { [weak talks] _ in talks?.touch() },
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification).sink { [weak talks] _ in talks?.touch() },
            Timer.publish(every: 8, tolerance: 2, on: .main, in: .common).autoconnect().sink { [weak talks] _ in talks?.touch() },
            cloud.$isOn.removeDuplicates().sink { [weak talks] on in if !on { talks?.reset() } },
        ]
        Task { await chat.prepare(); talks.touch() }
    }

    // MARK: Endereços

    static func name(_ persona: String) -> String { persona == LocalChatPersona.sig.rawValue ? "chomp" : persona }
    static func talk(_ group: String) -> String { group == ProjectBook.board ? CloudLine.team : ProjectsViewModel.bot(in: group) == nil ? "project/" + group : group }
    private static func talk(_ chat: LocalChatConversation) -> String { "agent/\(name(chat.persona.rawValue))/\(chat.id)" }
    private static func who(_ author: GroupMessage.Author) -> String {
        switch author { case .you: CloudLine.you; case .bot(let id): "bot/" + id; case .team(let person): "agent/" + name(person.rawValue) }
    }
    private static func author(_ who: String) -> GroupMessage.Author? {
        if who == CloudLine.you { return .you }
        let parts = who.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        return parts[0] == "bot" ? .bot(parts[1]) : GroupWorker.persona(parts[1]).map { .team($0) }
    }

    // MARK: O que pode ir

    /// Só as perguntas já respondidas sem saúde, com as respostas delas. `open` é o pedido que alguém responde agora:
    /// entra sem resposta para quem está respondendo, e nunca para mandar ao iCloud.
    static func shareable(_ messages: [GroupMessage], in group: String, open: String? = nil, by cloud: TalkCloud? = shared) -> [GroupMessage] {
        let risky = group == ProjectBook.board ? cloud : nil
        var turns: [String: [GroupMessage]] = [:], kept = Set<String>()
        var legacy: String?, ambiguous = Set<String>()
        for message in messages {
            if let id = message.questionID {
                turns[id, default: []].append(message)
                legacy = nil
            } else if message.author == .you {
                // Em históricos sem vínculo, duas perguntas seguidas não identificam a dona da resposta.
                if let previous = legacy, turns[previous]?.count == 1 { ambiguous.insert(message.id) }
                legacy = message.id
                turns[message.id] = [message]
            } else if let legacy {
                turns[legacy, default: []].append(message)
            } else if message.stays != true && risky?.isUnmarked(message.date) != true {
                kept.insert(message.id)
            }
        }
        for (id, turn) in turns {
            guard let question = turn.first, question.author == .you, question.id == id,
                  !turn.contains(where: { $0.stays == true || $0.pending == true || risky?.isUnmarked($0.date) == true }),
                  id == open || (!ambiguous.contains(id) && turn.contains(where: \.isAnswer)) else { continue }
            kept.formUnion(turn.map(\.id))
        }
        return messages.filter { kept.contains($0.id) }
    }

    /// Nas conversas individuais não há fila de grupo. Cada resposta acompanha a pergunta anterior.
    static func clean<Line>(_ lines: [Line], isYou: (Line) -> Bool, isAnswer: (Line) -> Bool, stays: (Line) -> Bool) -> [Line] {
        let starts = lines.indices.filter { isYou(lines[$0]) }
        return lines[..<(starts.first ?? lines.count)].filter { !stays($0) } + zip(starts, starts.dropFirst() + [lines.count]).flatMap { start, end -> [Line] in
            let turn = lines[start..<end]
            return !turn.contains(where: stays) && turn.dropFirst().contains(where: isAnswer) ? Array(turn) : []
        }
    }
    /// Uma fala de antes desta versão não diz se usou saúde: na dúvida, fica.
    private func isUnmarked(_ date: Date) -> Bool { date < since }

    private func lines() -> [CloudLine]? {
        guard let kept = chat.settled, !projects.isUnreadable else { return nil }
        var result: [CloudLine] = []
        for (group, messages) in projects.book.messages where group == ProjectBook.board || projects.project(group) != nil {
            for message in Self.shareable(messages, in: group, by: self) where UUID(uuidString: message.id) != nil {
                result.append(CloudLine(id: message.id, talk: Self.talk(group), who: Self.who(message.author), text: Self.text(message, projects.members(of: group)), date: message.date, by: message.by, isNotice: message.kind == .failed ? true : nil))
            }
        }
        for item in kept where UUID(uuidString: item.id) != nil {
            let risky = item.persona == .rita || item.persona == .sig
            for message in Self.clean(item.messages.filter { $0.role != .system }, isYou: { $0.role == .user }, isAnswer: { $0.handoff == nil }, stays: { $0.stays == true || (risky && self.isUnmarked($0.date)) }) where UUID(uuidString: message.id) != nil {
                result.append(CloudLine(id: message.id, talk: Self.talk(item), who: message.role == .user ? CloudLine.you : "agent/" + Self.name(item.persona.rawValue), text: message.text, date: message.date, by: message.answeredBy))
            }
        }
        return result
    }

    /// "Para Ana: …", como a passagem aparece no iPhone.
    private static func text(_ message: GroupMessage, _ members: [ProjectsViewModel.Member]) -> String {
        func name(_ who: GroupMessage.Author) -> String { members.first { $0.author == who }?.name ?? { if case .team(let person) = who { person.title } else { "Bot" } }() }
        switch message.kind {
        case .passed(let to): return tr("Para \(name(to)): ", "To \(name(to)): ") + message.text
        case .asked(let to): return tr("Pergunta para \(name(to)): ", "Question for \(name(to)): ") + message.text
        case .said, .summary, .failed:
            guard let to = message.calls, message.kind == .said else { return message.text }
            if to == .you { return GroupWorker.callsYou(message.text) ? message.text : tr("@Você ", "@You ") + message.text }
            return "@\(name(to)) " + message.text
        }
    }

    // MARK: O que chega

    func write(_ line: CloudLine) { _ = take([line], removing: []) }

    private func take(_ new: [CloudLine], removing gone: Set<String>) -> Set<String>? {
        var groups: [String: [GroupMessage]] = [:], chats: [CloudLine] = []
        for line in new {
            if line.talk.hasPrefix("agent/") { chats.append(line); continue }
            guard let author = Self.author(line.who) else { continue }
            let group = line.talk == CloudLine.team ? ProjectBook.board : line.talk.hasPrefix("project/") ? String(line.talk.dropFirst(8)) : line.talk
            groups[group, default: []].append(GroupMessage(id: line.id, author: author, text: line.text, date: line.date, kind: line.isNotice == true ? .failed : .said, by: line.by))
        }
        guard let first = projects.take(groups, removing: gone), let second = chat.take(chats, removing: gone) else { return nil }
        return first.union(second)
    }
}
