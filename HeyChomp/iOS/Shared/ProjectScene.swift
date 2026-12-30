import SwiftUI

// MARK: Os passos da animação

/// O iOS não roda animação contínua num widget: ele anima a passagem de um momento para o outro. Cada notícia do Mac vira uma
/// sequência de momentos: a equipe, a lista de nomes, quem foi chamado, os passos, e o pronto quando ele termina.
struct ProjectEntry {
    enum Stage: Equatable { case team, names, work(Int), done }
    let date: Date
    let team: SnapshotTeam?
    let stage: Stage
    var beat = 0
}

enum ProjectScript {
    static func entries(_ team: SnapshotTeam?, from now: Date) -> [ProjectEntry] {
        guard let team, let work = team.work, team.bots.contains(where: { $0.id == work.bot }) else { return (0..<6).map { ProjectEntry(date: now.addingTimeInterval(Double($0) * 300), team: team, stage: .team, beat: $0) } }
        var quiet = team; quiet.work = nil
        // Pronto há mais de dois minutos já não é novidade.
        if work.isDone {
            guard now.timeIntervalSince(work.date) < 120 else { return [ProjectEntry(date: now, team: quiet, stage: .team)] }
            return [ProjectEntry(date: now, team: team, stage: .work(0)), ProjectEntry(date: now.addingTimeInterval(2), team: team, stage: .done, beat: 1), ProjectEntry(date: now.addingTimeInterval(60), team: quiet, stage: .team, beat: 2)]
        }
        // Sem notícia do Mac por 45 minutos, ninguém aparece como trabalhando.
        let last = (work.seen ?? work.date).addingTimeInterval((work.seen == nil ? 45 : 12) * 60)
        guard last > now else { return [ProjectEntry(date: now, team: quiet, stage: .team)] }
        var list: [ProjectEntry] = [], at = 0.0
        if now.timeIntervalSince(work.date) < 12 {
            list = [ProjectEntry(date: now, team: team, stage: .team), ProjectEntry(date: now.addingTimeInterval(1), team: team, stage: .names, beat: 1)]; at = 2.5
            for step in work.steps.indices { list.append(ProjectEntry(date: now.addingTimeInterval(at), team: team, stage: .work(step), beat: list.count)); at += 2 }
        } else {
            // A entrada é só para quem acabou de ser chamado: notícia nova no meio do trabalho mostra logo o passo de agora.
            list = [ProjectEntry(date: now, team: team, stage: .work(work.steps.count - 1), beat: 3)]; at = 10
        }
        // Depois da entrada, ele só olha para os lados: a cada 10 segundos no começo, a cada minuto depois.
        for turn in 0..<40 { list.append(ProjectEntry(date: now.addingTimeInterval(at), team: team, stage: .work(work.steps.count - 1), beat: list.count)); at += turn < 18 ? 10 : 60 }
        return list.filter { $0.date < last } + [ProjectEntry(date: last, team: quiet, stage: .team)]
    }
}

// MARK: O desenho

struct ProjectContent: View {
    let entry: ProjectEntry

    var body: some View {
        if let team = entry.team, !team.bots.isEmpty {
            GeometryReader { area in scene(team, area.size) }.animation(.spring(duration: 0.8, bounce: 0.18), value: entry.beat).privacySensitive()
        } else {
            VStack(alignment: .leading) {
                Image(decorative: Agent.chomp.figure).resizable().scaledToFit().frame(width: 44); Spacer()
                Text(entry.team == nil ? tr("Abra o HeyChomp e crie um projeto.", "Open HeyChomp and create a project.") : tr("Este projeto ainda não tem bots.", "This project has no bots yet.")).font(.footnote).foregroundStyle(Palette.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
        }
    }

    private var caller: UUID? { switch entry.stage { case .work, .done: entry.team?.work?.bot; default: nil } }

    private func scene(_ team: SnapshotTeam, _ size: CGSize) -> some View {
        let bots = Array(ordered(team).prefix(4)), names = entry.stage == .names, tint = color(team)
        return ZStack {
            // A luz de baixo tem a cor de quem trabalha, e fica menta quando termina.
            LinearGradient(colors: [tint.opacity(0), tint.opacity(caller == nil ? 0 : 0.42)], startPoint: UnitPoint(x: 0.5, y: 0.35), endPoint: .bottom)
            ForEach(Array(bots.enumerated()), id: \.element.id) { index, bot in
                let spot = place(index, bots.count, bot.id, size)
                BotFace(color: bot.color, trait: bot.trait, size: spot.side, gaze: gaze(index), isHappy: entry.stage == .done && bot.id == caller)
                    .position(x: spot.center.x, y: spot.center.y - spot.side * 0.07).opacity(caller == nil || caller == bot.id ? 1 : 0)
                Text(bot.name).font(.footnote.weight(.medium)).lineLimit(1).foregroundStyle(Palette.ink)
                    .frame(width: max(20, size.width - 76), alignment: .leading)
                    .position(x: 58 + max(20, size.width - 76) / 2, y: spot.center.y).opacity(names ? 1 : 0)
            }
            if let caller, let bot = team.bots.first(where: { $0.id == caller }), let work = team.work { report(bot, work, tint).transition(.opacity) }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(spoken(team))
    }

    /// O nome em cima; embaixo, o passo de agora em destaque e o anterior subindo.
    private func report(_ bot: SnapshotTeam.Bot, _ work: SnapshotTeam.Work, _ tint: Color) -> some View {
        VStack(spacing: 2) {
            Text(bot.name).font(.caption).foregroundStyle(Palette.muted)
            Spacer()
            if case .work(let step) = entry.stage {
                if step > 0 { Text(work.steps[step - 1]).font(.caption2).foregroundStyle(Palette.muted).lineLimit(1).transition(.push(from: .bottom)) }
                Text(work.steps[min(step, work.steps.count - 1)]).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8).id(step).transition(.push(from: .bottom))
            } else {
                Label(tr("Pronto", "Done"), systemImage: "checkmark").font(.footnote.weight(.medium)).foregroundStyle(tint).transition(.push(from: .bottom))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 12).frame(maxWidth: .infinity)
    }

    /// Quem foi chamado aparece sempre, mesmo num projeto com mais de quatro bots.
    private func ordered(_ team: SnapshotTeam) -> [SnapshotTeam.Bot] {
        guard let id = team.work?.bot, let at = team.bots.firstIndex(where: { $0.id == id }), at > 3 else { return team.bots }
        var bots = team.bots; bots.swapAt(3, at); return bots
    }

    private func color(_ team: SnapshotTeam) -> Color {
        guard entry.stage != .done, let bot = team.bots.first(where: { $0.id == team.work?.bot }) else { return Palette.accent }
        return Color(hex: bot.color)
    }

    private func place(_ index: Int, _ count: Int, _ id: UUID, _ size: CGSize) -> (center: CGPoint, side: CGFloat) {
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        if let caller { return id == caller ? (CGPoint(x: middle.x, y: middle.y - 6), min(size.width, size.height) * 0.5) : (CGPoint(x: middle.x, y: middle.y + 10), 20) }
        if entry.stage == .names { let row = min(34, (size.height - 20) / CGFloat(count)); return (CGPoint(x: 34, y: middle.y + (CGFloat(index) - CGFloat(count - 1) / 2) * row), 28) }
        if count == 1 { return (middle, min(size.width, size.height) * 0.6) }
        if size.width > size.height * 1.5 { return (CGPoint(x: size.width * (CGFloat(index) + 0.5) / CGFloat(count), y: middle.y), min(72, size.width / CGFloat(count) * 0.8)) }
        // De dois em dois; o que sobra fica no meio.
        let rows = (count + 1) / 2, row = index / 2, alone = index == count - 1 && count % 2 == 1, side = size.width * 0.37
        return (CGPoint(x: alone ? middle.x : size.width * (index % 2 == 0 ? 0.29 : 0.71), y: rows == 1 ? middle.y : size.height * (row == 0 ? 0.29 : 0.71)), side)
    }

    private func gaze(_ index: Int) -> CGSize {
        let turns = [CGSize(width: -1, height: 0), CGSize(width: 0.9, height: -1), CGSize(width: 0, height: 1), CGSize(width: 1, height: 0.4)]
        return turns[(entry.beat + index * 3) % turns.count]
    }

    private func spoken(_ team: SnapshotTeam) -> String {
        guard let work = team.work, let bot = team.bots.first(where: { $0.id == work.bot }) else { return tr("\(team.name): todos livres", "\(team.name): everyone is free") }
        return "\(team.name): \(bot.name), " + (work.isDone ? tr("pronto", "done") : work.steps.last ?? "")
    }
}
