import Foundation

/// O que o cartão de permissão desenha: só o que o pedido traz de verdade. Um aparelho mais antigo ignora a cena,
/// e uma forma que ele não conhece vira a porta.
struct PermitScene: Codable, Hashable, Sendable {
    enum Form: String, Sendable { case hole, day, plane, coin, branch, ring, gate }
    var form: String
    var name = ""
    var start: Date?
    var minutes: Int?
    var shape: Form { Form(rawValue: form) ?? .gate }

    init(_ form: Form, _ name: String = "", start: Date? = nil, minutes: Int? = nil) {
        self.form = form.rawValue; self.name = name; self.start = start; self.minutes = minutes
    }

    /// Do pedido de uma ferramenta do Mac. Apagar, enviar, publicar e gastar mandam na cena, seja qual for a ferramenta.
    init(tool: String, kind: String, target: String, start: Date? = nil, minutes: Int? = nil) {
        let path = target.contains("/") ? (target as NSString).lastPathComponent : target
        let name = target == tool ? "" : path
        switch (tool, kind) {
        case (_, "delete"): self.init(.hole, name)
        case ("create_event", _), ("update_event", _), ("add_reminder", _):
            if start == nil { self.init(.gate, name) } else { self.init(.day, name, start: start, minutes: minutes) }
        case (_, "send"), ("pass_task", _): self.init(.plane, name)
        case (_, "spend"): self.init(.coin, name)
        case (_, "publish"): self.init(.branch, name)
        case ("start_break", _): self.init(.ring, "", minutes: minutes)
        case ("run_command", _), ("shell", _), ("codex.commandExecution", _), ("codex.permissions", _): self.init(.gate, "Terminal")
        default: self.init(.gate, name)
        }
    }
}
