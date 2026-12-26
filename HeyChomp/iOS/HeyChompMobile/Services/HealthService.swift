import HealthKit
import Observation
import UIKit

/// Lê o app Saúde para a Rita. Só leitura: o app não grava nada lá e não manda nada para fora.
@MainActor
@Observable
final class HealthService {
    private(set) var days: [HealthDay] = []
    private(set) var workouts: [HealthWorkout] = []
    private(set) var aerobic: HealthReading?
    /// Última medida do coração e a hora dela. O repouso é uma por dia, calculada pelo Apple Watch.
    private(set) var pulse: HealthReading?
    private(set) var lastResting: HealthReading?
    private(set) var weight: HealthReading?
    private(set) var isLoading = false
    /// A folha do sistema já foi mostrada. O iOS não conta se a pessoa negou a leitura.
    private(set) var hasAsked = false
    /// Os batimentos entraram depois: quem já tinha liberado o resto continua vendo tudo e libera só eles.
    private(set) var asksForHeart = false
    /// O mesmo para tempo de pé, gasto em repouso e movimento do iPhone.
    private(set) var asksForMovement = false
    /// A última vez que o Apple Watch ou o iPhone viram a pessoa andando ou de pé.
    private(set) var movedAt: Date?
    @ObservationIgnored private let motion = MotionService()
    /// Anéis, alimentação e corpo. Só o que existir no Saúde aparece.
    private(set) var facts: [HealthFact] = []
    private static let movement: Set<HKObjectType> = Set(sources.map { HKQuantityType($0.id) as HKObjectType }).union([HKQuantityType(.basalEnergyBurned), HKObjectType.activitySummaryType(), HKCharacteristicType(.dateOfBirth)])

    /// De onde sai cada número. `scale` leva a unidade do Saúde à que a tela mostra.
    private static let sources: [(kind: HealthFact.Kind, id: HKQuantityTypeIdentifier, unit: HKUnit, scale: Double)] = [
        (.exercise, .appleExerciseTime, .minute(), 1), (.standing, .appleStandTime, .minute(), 1), (.distance, .distanceWalkingRunning, .meter(), 0.001), (.cycled, .distanceCycling, .meter(), 0.001),
        (.swum, .distanceSwimming, .meter(), 1), (.flights, .flightsClimbed, .count(), 1), (.eaten, .dietaryEnergyConsumed, .kilocalorie(), 1), (.protein, .dietaryProtein, .gram(), 1),
        (.carbs, .dietaryCarbohydrates, .gram(), 1), (.fat, .dietaryFatTotal, .gram(), 1), (.water, .dietaryWater, .literUnit(with: .milli), 1), (.caffeine, .dietaryCaffeine, .gramUnit(with: .milli), 1),
        (.walkingHeart, .walkingHeartRateAverage, perMinute, 1), (.recovery, .heartRateRecoveryOneMinute, perMinute, 1), (.breathing, .respiratoryRate, perMinute, 1), (.oxygen, .oxygenSaturation, .percent(), 100),
        (.wristTemperature, .appleSleepingWristTemperature, .degreeCelsius(), 1), (.bodyFat, .bodyFatPercentage, .percent(), 100), (.leanMass, .leanBodyMass, .gramUnit(with: .kilo), 1), (.height, .height, .meter(), 100),
    ]
    /// Batimento médio de cada minuto dos treinos.
    private(set) var beats: [UUID: [Int]] = [:]

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored var onChange: @MainActor () -> Void = {}
    @ObservationIgnored var onNews: @MainActor () async -> Void = {}
    @ObservationIgnored private var watching = false
    @ObservationIgnored private var news: Task<Void, Never>?

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }
    var hasData: Bool { !workouts.isEmpty || days.contains { $0.sleepMinutes != nil || $0.steps != nil || $0.restingHeart != nil } }

    private var types: Set<HKObjectType> {
        [HKCategoryType(.sleepAnalysis), HKQuantityType(.stepCount), HKQuantityType(.activeEnergyBurned), HKQuantityType(.restingHeartRate),
         HKQuantityType(.heartRateVariabilitySDNN), HKQuantityType(.vo2Max), HKQuantityType(.bodyMass), HKObjectType.workoutType()]
    }

    func request() async {
        guard isAvailable else { return }
        try? await store.requestAuthorization(toShare: [], read: types.union([HKQuantityType(.heartRate)]).union(Self.movement))
        _ = await motion.lastMove(asks: true)
        await reload()
        await readMovement()
        watchForNews()
    }

    /// O iOS acorda o app quando chega treino, sono ou medida nova, mesmo fechado. Ele decide a hora:
    /// treino e sono costumam vir logo; passos, no máximo de hora em hora. Bloqueado, a Saúde não abre.
    func watchForNews() {
        guard isAvailable, !watching, !UserDefaults.standard.bool(forKey: "reviewHealth") else { return }
        watching = true
        Task {
            guard (try? await store.statusForAuthorizationRequest(toShare: [], read: types)) == .unnecessary else { watching = false; return }
            // O batimento chega do relógio de poucos em poucos minutos: é o despertador mais frequente que existe aqui.
            for type in types.union([HKQuantityType(.heartRate), HKQuantityType(.appleStandTime)]).compactMap({ $0 as? HKSampleType }) {
                let query = HKObserverQuery(sampleType: type, predicate: nil) { @Sendable [weak self] _, done, error in
                    nonisolated(unsafe) let done = done
                    Task { @MainActor in
                        if error == nil { await self?.tellNews() }
                        done()
                    }
                }
                store.execute(query)
                try? await store.enableBackgroundDelivery(for: type, frequency: type == HKQuantityType(.stepCount) || type == HKQuantityType(.activeEnergyBurned) ? .hourly : .immediate)
            }
        }
    }

    /// Vários avisos juntos viram uma leitura só.
    private func tellNews() async {
        if let news { await news.value; return }
        let task = Task { try? await Task.sleep(for: .seconds(2)); await onNews() }
        news = task
        await task.value
        news = nil
    }

    /// Vale mesmo com o iPhone bloqueado: aí só o chip de movimento responde.
    func readMovement(now: Date = .now) async {
        guard hasAsked, !UserDefaults.standard.bool(forKey: "reviewHealth") else { return }
        var found = [movedAt, await motion.lastMove(now: now)]
        if UIApplication.shared.isProtectedDataAvailable {
            async let steps = samples(.stepCount, .count(), since: now.addingTimeInterval(-7200))
            async let standing = samples(.appleStandTime, .minute(), since: now.addingTimeInterval(-7200))
            found.append(Self.lastWalk(await steps)); found.append(await standing.last { $0.value > 0 }?.end)
            found += workouts.prefix(3).map { $0.start.addingTimeInterval(Double($0.minutes) * 60) }
        }
        movedAt = found.compactMap { $0 }.filter { $0 <= now.addingTimeInterval(60) }.max()
    }

    private func readFacts(now: Date = .now) async -> [HealthFact] {
        let calendar = Calendar.current, today = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 1, to: today) else { return [] }
        let reads = Self.sources.map { source in
            Task {
                if source.kind.isDaily { return await self.daily(source.id, source.unit, .cumulativeSum, from: today, to: end)[today].map { HealthFact(kind: source.kind, value: $0 * source.scale, date: today) } }
                return await self.latest(source.id, source.unit).map { HealthFact(kind: source.kind, value: $0.value * source.scale, date: $0.date) }
            }
        }
        var found: [HealthFact] = []
        for read in reads { if let fact = await read.value { found.append(fact) } }
        var day = calendar.dateComponents([.era, .year, .month, .day], from: today); day.calendar = calendar
        if let rings = try? await HKActivitySummaryQueryDescriptor(predicate: HKQuery.predicateForActivitySummary(with: day)).result(for: store).first {
            let goals: [(HealthFact.Kind, Double?)] = [(.moveGoal, rings.activeEnergyBurnedGoal.doubleValue(for: .kilocalorie())), (.exerciseGoal, rings.exerciseTimeGoal?.doubleValue(for: .minute())),
                                                       (.standHours, rings.appleStandHours.doubleValue(for: .count())), (.standGoal, rings.standHoursGoal?.doubleValue(for: .count()))]
            found += goals.compactMap { kind, value in value.flatMap { $0 > 0 ? HealthFact(kind: kind, value: $0, date: today) : nil } }
        }
        if let born = try? store.dateOfBirthComponents().date, let years = calendar.dateComponents([.year], from: born, to: now).year, years > 0 { found.append(HealthFact(kind: .age, value: Double(years), date: today)) }
        let order = HealthFact.Kind.allCases
        return found.sorted { order.firstIndex(of: $0.kind)! < order.firstIndex(of: $1.kind)! }
    }

    /// Passos em ritmo de caminhada. Levantar o braço rende um ou dois e não conta.
    nonisolated static func lastWalk(_ steps: [(start: Date, end: Date, value: Double)]) -> Date? {
        steps.last { $0.value >= 15 && $0.value / max(1, $0.end.timeIntervalSince($0.start)) >= 0.4 }?.end
    }

    private func samples(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, since: Date) async -> [(start: Date, end: Date, value: Double)] {
        let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: since, end: nil))], sortDescriptors: [SortDescriptor(\.endDate)])
        return ((try? await query.result(for: store)) ?? []).map { ($0.startDate, $0.endDate, $0.quantity.doubleValue(for: unit)) }
    }

    func reload() async {
        guard isAvailable, !isLoading else { return }
        // Com o iPhone bloqueado a Saúde não responde: uma leitura vazia apagaria a última boa.
        guard UIApplication.shared.isProtectedDataAvailable else { return }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "reviewHealth") { loadReview(); return }
        #endif
        hasAsked = (try? await store.statusForAuthorizationRequest(toShare: [], read: types)) == .unnecessary
        guard hasAsked else { return }
        asksForHeart = (try? await store.statusForAuthorizationRequest(toShare: [], read: [HKQuantityType(.heartRate)])) == .shouldRequest
        asksForMovement = (try? await store.statusForAuthorizationRequest(toShare: [], read: Self.movement)) == .shouldRequest || !MotionService.isAsked
        isLoading = true
        defer { isLoading = false }

        let calendar = Calendar.current, today = calendar.startOfDay(for: .now)
        guard let first = calendar.date(byAdding: .day, value: -34, to: today), let end = calendar.date(byAdding: .day, value: 1, to: today) else { return }
        async let steps = daily(.stepCount, .count(), .cumulativeSum, from: first, to: end)
        async let energy = daily(.activeEnergyBurned, .kilocalorie(), .cumulativeSum, from: first, to: end)
        async let basal = daily(.basalEnergyBurned, .kilocalorie(), .cumulativeSum, from: first, to: end)
        async let resting = daily(.restingHeartRate, HKUnit.count().unitDivided(by: .minute()), .discreteAverage, from: first, to: end)
        async let variability = daily(.heartRateVariabilitySDNN, .secondUnit(with: .milli), .discreteAverage, from: first, to: end)
        async let nights = sleep(from: first, to: end)
        async let training = recentWorkouts(since: calendar.date(byAdding: .day, value: -89, to: today) ?? first)
        async let lastAerobic = latest(.vo2Max, HKUnit(from: "ml/kg*min"))
        async let lastWeight = latest(.bodyMass, .gramUnit(with: .kilo))
        async let lastPulse = latest(.heartRate, Self.perMinute)
        async let lastRest = latest(.restingHeartRate, Self.perMinute)
        let read = await (steps, energy, resting, variability, nights), still = await basal
        let before = (days, workouts, aerobic, weight, pulse, lastResting)

        days = (0..<35).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: first) else { return nil }
            var item = read.4[day] ?? HealthDay(date: day)
            item.steps = read.0[day].map { Int($0) }
            item.energy = read.1[day].map { Int($0) }
            item.restingEnergy = still[day].map { Int($0) }
            item.restingHeart = read.2[day]
            item.variability = read.3[day]
            return item
        }
        (workouts, aerobic, weight) = await (training, lastAerobic, lastWeight)
        (pulse, lastResting) = await (lastPulse, lastRest)
        facts = await readFacts()
        // Relido a cada meio minuto: só avisa quando mudou de fato.
        if before != (days, workouts, aerobic, weight, pulse, lastResting) { onChange() }
        if !asksForHeart { for item in workouts where beats[item.id] == nil { beats[item.id] = await minutes(of: item) } }
    }

    /// Com a tela aberta, cada medida que chega do Apple Watch aparece na hora.
    func followPulse() async {
        guard isAvailable, !asksForHeart, !UserDefaults.standard.bool(forKey: "reviewHealth") else { return }
        let query = HKAnchoredObjectQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.heartRate), predicate: HKQuery.predicateForSamples(withStart: .now.addingTimeInterval(-3600), end: nil))], anchor: nil)
        do {
            for try await update in query.results(for: store) {
                guard let last = update.addedSamples.max(by: { $0.endDate < $1.endDate }), last.endDate > pulse?.date ?? .distantPast else { continue }
                pulse = HealthReading(value: last.quantity.doubleValue(for: Self.perMinute), date: last.endDate)
            }
        } catch {}
    }

    private static let perMinute = HKUnit.count().unitDivided(by: .minute())

    #if DEBUG
    /// `-reviewHealth YES`: números de teste para conferir o desenho. Não existe no app publicado.
    func loadReview() {
        let today = Calendar.current.startOfDay(for: .now)
        hasAsked = true
        days = (0..<35).map { index in
            let date = today.addingTimeInterval(Double(index - 34) * 86_400), wave = sin(Double(index))
            return HealthDay(date: date, sleepMinutes: 430 + Int(wave * 50), deepMinutes: 70, sleepStart: date.addingTimeInterval(-1800), sleepEnd: date.addingTimeInterval(24_600),
                             steps: 7200 + Int(wave * 2500), energy: 450, restingHeart: 57 + wave * 2, variability: 52 - wave * 6)
        }
        facts = [HealthFact(kind: .exercise, value: 41, date: today), HealthFact(kind: .distance, value: 6.3, date: today), HealthFact(kind: .moveGoal, value: 600, date: today)]
        workouts = [1, 3, 4, 8, 12].enumerated().map { index, back in
            HealthWorkout(id: UUID(), activity: index == 1 ? .strength : .running, start: .now.addingTimeInterval(Double(-back + 1) * 86_400 - 7200), minutes: 35 + index * 6, kilometers: index == 1 ? nil : 5.2, calories: 320, source: "Teste")
        }
        beats = Dictionary(uniqueKeysWithValues: workouts.map { item in (item.id, (0..<item.minutes).map { 118 + min(48, $0 * 3) + Int(sin(Double($0)) * 9) }) })
        aerobic = HealthReading(value: 43.8, date: today); weight = HealthReading(value: 74.2, date: today)
        pulse = HealthReading(value: 64, date: .now.addingTimeInterval(-240)); lastResting = HealthReading(value: 56, date: today)
        onChange()
    }
    #endif

    // MARK: Consultas

    private func minutes(of item: HealthWorkout) async -> [Int] {
        let end = item.start.addingTimeInterval(Double(max(1, item.minutes)) * 60), unit = HKUnit.count().unitDivided(by: .minute())
        let query = HKStatisticsCollectionQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(.heartRate), predicate: HKQuery.predicateForSamples(withStart: item.start, end: end)),
                                                          options: .discreteAverage, anchorDate: item.start, intervalComponents: DateComponents(minute: 1))
        return ((try? await query.result(for: store))?.statistics() ?? []).compactMap { $0.averageQuantity().map { Int($0.doubleValue(for: unit).rounded()) } }
    }

    private func daily(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ options: HKStatisticsOptions, from: Date, to: Date) async -> [Date: Double] {
        let query = HKStatisticsCollectionQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: from, end: to)),
                                                          options: options, anchorDate: from, intervalComponents: DateComponents(day: 1))
        guard let collection = try? await query.result(for: store) else { return [:] }
        var result: [Date: Double] = [:]
        for item in collection.statistics() {
            let quantity = options == .cumulativeSum ? item.sumQuantity() : item.averageQuantity()
            if let value = quantity?.doubleValue(for: unit) { result[Calendar.current.startOfDay(for: item.startDate)] = value }
        }
        return result
    }

    private func latest(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit) async -> HealthReading? {
        let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id))], sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        return (try? await query.result(for: store))?.first.map { HealthReading(value: $0.quantity.doubleValue(for: unit), date: $0.endDate) }
    }

    /// A noite conta para o dia em que a pessoa acorda. O corte é às 18h.
    private func sleep(from: Date, to: Date) async -> [Date: HealthDay] {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .hour, value: -6, to: from) ?? from
        let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: HKQuery.predicateForSamples(withStart: start, end: to))],
                                            sortDescriptors: [SortDescriptor(\.startDate)])
        let asleep = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
        let samples = ((try? await query.result(for: store)) ?? []).filter { asleep.contains($0.value) }
        let nights = Dictionary(grouping: samples) { sample in
            calendar.startOfDay(for: calendar.date(byAdding: .hour, value: 6, to: sample.endDate) ?? sample.endDate)
        }
        return nights.reduce(into: [:]) { result, night in
            let intervals = night.value.map { DateInterval(start: $0.startDate, end: $0.endDate) }
            let deep = night.value.filter { $0.value == HKCategoryValueSleepAnalysis.asleepDeep.rawValue }.map { DateInterval(start: $0.startDate, end: $0.endDate) }
            var day = HealthDay(date: night.key)
            day.sleepMinutes = Int(HealthInsights.union(intervals) / 60)
            day.deepMinutes = deep.isEmpty ? nil : Int(HealthInsights.union(deep) / 60)
            day.sleepStart = intervals.map(\.start).min()
            day.sleepEnd = intervals.map(\.end).max()
            result[night.key] = day
        }
    }

    private func recentWorkouts(since: Date) async -> [HealthWorkout] {
        let query = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForSamples(withStart: since, end: nil))], sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)])
        return ((try? await query.result(for: store)) ?? []).map { item in
            let distance = item.statistics(for: HKQuantityType(.distanceWalkingRunning)) ?? item.statistics(for: HKQuantityType(.distanceCycling)) ?? item.statistics(for: HKQuantityType(.distanceSwimming))
            return HealthWorkout(id: item.uuid, activity: Self.activity(item.workoutActivityType), start: item.startDate, minutes: Int(item.duration / 60),
                                 kilometers: distance?.sumQuantity()?.doubleValue(for: .meterUnit(with: .kilo)),
                                 calories: item.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity().map { Int($0.doubleValue(for: .kilocalorie())) },
                                 source: item.sourceRevision.source.name)
        }
    }

    private static func activity(_ type: HKWorkoutActivityType) -> HealthActivity {
        switch type {
        case .running: .running
        case .walking: .walking
        case .hiking: .hiking
        case .cycling: .cycling
        case .swimming: .swimming
        case .traditionalStrengthTraining, .functionalStrengthTraining: .strength
        case .coreTraining: .core
        case .highIntensityIntervalTraining: .intervals
        case .yoga: .yoga
        case .pilates: .pilates
        case .soccer: .soccer
        case .tennis: .tennis
        case .rowing: .rowing
        case .elliptical: .elliptical
        case .cardioDance, .socialDance: .dance
        case .martialArts, .boxing, .kickboxing: .fighting
        default: .other
        }
    }
}
