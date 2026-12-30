import Foundation

/// Saúde da Rita, igual no iPhone e no Mac: este arquivo é compilado pelos dois projetos, para a
/// mesma noite nunca dar duas notas. O iPhone lê o app Saúde; o Mac só mostra o que o iPhone mandar.
/// Os textos ficam em português e inglês porque o Mac tem os dois.

/// Um dia lido do app Saúde. Campo vazio: o Saúde não tem ou a pessoa não liberou.
struct HealthDay: Identifiable, Hashable, Codable, Sendable {
    var date: Date
    var sleepMinutes: Int?
    var deepMinutes: Int?
    var sleepStart: Date?
    var sleepEnd: Date?
    var steps: Int?
    var energy: Int?
    /// O que o corpo gasta parado.
    var restingEnergy: Int?
    var restingHeart: Double?
    var variability: Double?
    var id: Date { date }
    var isEmpty: Bool { sleepMinutes == nil && steps == nil && energy == nil && restingHeart == nil && variability == nil }
}

enum HealthActivity: String, Codable, Sendable, CaseIterable {
    case running, walking, hiking, cycling, swimming, strength, core, intervals, yoga, pilates, soccer, tennis, rowing, elliptical, dance, fighting, other

    /// Um tipo que esta versão não conhece vira "Treino", em vez de derrubar a leitura inteira.
    init(from decoder: any Decoder) throws { self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other }

    func title(_ en: Bool = false) -> String {
        switch self {
        case .running: en ? "Run" : "Corrida"
        case .walking: en ? "Walk" : "Caminhada"
        case .hiking: en ? "Hike" : "Trilha"
        case .cycling: en ? "Cycling" : "Bicicleta"
        case .swimming: en ? "Swim" : "Natação"
        case .strength: en ? "Strength" : "Força"
        case .core: en ? "Core" : "Abdômen"
        case .intervals: en ? "Intervals" : "Intervalado"
        case .yoga: en ? "Yoga" : "Ioga"
        case .pilates: "Pilates"
        case .soccer: en ? "Soccer" : "Futebol"
        case .tennis: en ? "Tennis" : "Tênis"
        case .rowing: en ? "Rowing" : "Remo"
        case .elliptical: en ? "Elliptical" : "Elíptico"
        case .dance: en ? "Dance" : "Dança"
        case .fighting: en ? "Martial arts" : "Luta"
        case .other: en ? "Workout" : "Treino"
        }
    }
    var symbol: String {
        switch self {
        case .running: "figure.run"
        case .walking: "figure.walk"
        case .hiking: "figure.hiking"
        case .cycling: "figure.outdoor.cycle"
        case .swimming: "figure.pool.swim"
        case .strength: "dumbbell.fill"
        case .core: "figure.core.training"
        case .intervals: "figure.highintensity.intervaltraining"
        case .yoga: "figure.yoga"
        case .pilates: "figure.pilates"
        case .soccer: "figure.soccer"
        case .tennis: "figure.tennis"
        case .rowing: "figure.rower"
        case .elliptical: "figure.elliptical"
        case .dance: "figure.dance"
        case .fighting: "figure.martial.arts"
        case .other: "figure.mixed.cardio"
        }
    }
}

struct HealthWorkout: Identifiable, Hashable, Codable, Sendable {
    var id: UUID
    var activity: HealthActivity
    var start: Date
    var minutes: Int
    var kilometers: Double?
    var calories: Int?
    var source: String
}

struct HealthReading: Hashable, Codable, Sendable {
    var value: Double
    var date: Date
}

/// O que um iPhone entrega ao Mac de uma vez: sempre o quadro inteiro, para uma leitura que a
/// pessoa desligou no iPhone também sumir do Mac.
///
/// Vai de aparelho a aparelho. Nunca por iCloud: a regra 5.1.3 (ii) da App Store proíbe guardar
/// informação pessoal de saúde lá.
/// O resto do Fitness e do Saúde: um número, com a unidade e de quando é. Uma lista só, para um dado
/// novo não pedir campo novo no iPhone, no Mac e no arquivo.
struct HealthFact: Hashable, Codable, Sendable {
    enum Kind: String, Codable, Sendable, CaseIterable {
        // Somados desde a meia-noite.
        case exercise, standing, distance, cycled, swum, flights, eaten, protein, carbs, fat, water, caffeine
        // Metas e horas dos anéis.
        case moveGoal, exerciseGoal, standHours, standGoal
        // Última medida.
        case walkingHeart, recovery, breathing, oxygen, wristTemperature, bodyFat, leanMass, height, age

        var isDaily: Bool { switch self { case .exercise, .standing, .distance, .cycled, .swum, .flights, .eaten, .protein, .carbs, .fat, .water, .caffeine, .moveGoal, .exerciseGoal, .standHours, .standGoal: true; default: false } }
        var unit: String {
            switch self {
            case .exercise, .standing, .exerciseGoal: "min"
            case .distance, .cycled: "km"
            case .swum: "m"
            case .flights, .age: ""
            case .eaten, .moveGoal: "kcal"
            case .protein, .carbs, .fat: "g"
            case .water: "ml"
            case .caffeine: "mg"
            case .standHours, .standGoal: "h"
            case .walkingHeart, .recovery: "bpm"
            case .breathing: "rpm"
            case .oxygen, .bodyFat: "%"
            case .wristTemperature: "°C"
            case .leanMass: "kg"
            case .height: "cm"
            }
        }
        func title(_ en: Bool) -> String {
            switch self {
            case .exercise: en ? "Exercise minutes today" : "Minutos de exercício hoje"
            case .standing: en ? "Minutes standing today" : "Minutos de pé hoje"
            case .distance: en ? "Walked and run today" : "Distância a pé hoje"
            case .cycled: en ? "Cycled today" : "Distância de bicicleta hoje"
            case .swum: en ? "Swum today" : "Distância nadando hoje"
            case .flights: en ? "Flights climbed today" : "Andares subidos hoje"
            case .eaten: en ? "Calories eaten today, as logged" : "Calorias ingeridas hoje, no que foi registrado"
            case .protein: en ? "Protein today, as logged" : "Proteína hoje, no que foi registrado"
            case .carbs: en ? "Carbs today, as logged" : "Carboidrato hoje, no que foi registrado"
            case .fat: en ? "Fat today, as logged" : "Gordura hoje, no que foi registrado"
            case .water: en ? "Water today, as logged" : "Água hoje, no que foi registrado"
            case .caffeine: en ? "Caffeine today, as logged" : "Cafeína hoje, no que foi registrado"
            case .moveGoal: en ? "Move ring goal" : "Meta do anel Mover"
            case .exerciseGoal: en ? "Exercise ring goal" : "Meta do anel Exercício"
            case .standHours: en ? "Hours with standing today" : "Horas em que ficou de pé hoje"
            case .standGoal: en ? "Stand ring goal" : "Meta do anel Ficar de pé"
            case .walkingHeart: en ? "Average walking heart rate" : "Batimento médio andando"
            case .recovery: en ? "Heart rate recovery in one minute" : "Recuperação do coração em um minuto"
            case .breathing: en ? "Respiratory rate" : "Respiração"
            case .oxygen: en ? "Blood oxygen" : "Oxigênio no sangue"
            case .wristTemperature: en ? "Wrist temperature asleep" : "Temperatura do pulso dormindo"
            case .bodyFat: en ? "Body fat" : "Gordura corporal"
            case .leanMass: en ? "Lean mass" : "Massa magra"
            case .height: en ? "Height" : "Altura"
            case .age: en ? "Age" : "Idade"
            }
        }
    }
    var kind: Kind
    var value: Double
    var date: Date
}

struct HealthSnapshot: Equatable, Codable, Sendable {
    static let currentVersion = 1
    var version = Self.currentVersion
    /// Nome do aparelho de origem, mostrado na tela.
    var device: String
    var readAt: Date
    /// Fuso de quem leu: um "dia" do iPhone continua o mesmo dia num Mac em outro fuso.
    var timeZone: String
    var sleepGoal: Int
    var stepGoal: Int
    var days: [HealthDay] = []
    var workouts: [HealthWorkout] = []
    var aerobic: HealthReading?
    var weight: HealthReading?
    /// Vazio nos quadros de antes da 178.
    var facts: [HealthFact]?

    var isEmpty: Bool { days.allSatisfy(\.isEmpty) && workouts.isEmpty && aerobic == nil && weight == nil }
    var calendar: Calendar {
        var calendar = Calendar.current
        if let zone = TimeZone(identifier: timeZone) { calendar.timeZone = zone }
        return calendar
    }
    func insights(now: Date) -> HealthInsights { HealthInsights(days: days, workouts: workouts, sleepGoal: sleepGoal, now: now, calendar: calendar) }
}

/// "45 min", "7h05".
enum HealthText {
    static func span(_ minutes: Int) -> String { minutes < 60 ? "\(minutes) min" : String(format: "%dh%02d", minutes / 60, minutes % 60) }
}
