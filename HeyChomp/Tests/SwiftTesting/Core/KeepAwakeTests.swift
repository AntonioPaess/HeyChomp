import AppKit
import Foundation
import Testing
import IOKit.pwr_mgt

extension MacContractsTests {
  @Suite(.tags(.utilities, .isolated)) @MainActor
  struct KeepAwakeTests {
    @Test("G14.03 · Lost native protection is recovered without changing the user's deadline")
    func lostAssertionRecovery() throws {
      let store = try TestDefaults(); defer { store.cleanup() }
      var clock = Date(timeIntervalSince1970: 1_800_000_000)
      let backend = CoreSampleAwake(), awake = KeepAwakeViewModel(backend: backend, defaults: store.value, now: { clock })
      defer { awake.stop(); awake.shutdown() }
      awake.request.minutes = 120; awake.request.keepDisplay = true; awake.start()
      let deadline = awake.request.end
      backend.held.removeAll(); clock += 60; awake.tick()
      #expect(awake.holding && backend.acquired == [true, true] && backend.released == [1])
      #expect(awake.request.end == deadline && awake.remaining == 7140)
      backend.held.removeAll(); backend.confirmsAcquisition = false; awake.tick()
      #expect(!awake.holding && awake.enabled && awake.error != nil)
      #expect(backend.released == [1, 2, 3] && awake.status == "Couldn't keep your Mac awake")
      backend.confirmsAcquisition = true; awake.tick()
      #expect(awake.holding && awake.error == nil && awake.request.end == deadline)
      awake.stop(); let count = backend.acquired.count; awake.tick()
      #expect(backend.acquired.count == count && !awake.holding)
    }

    @Test("G14.03 · An unconfirmed acquisition is released and never announced as success")
    func unconfirmedAcquisition() throws {
      let store = try TestDefaults(); defer { store.cleanup() }
      let backend = CoreSampleAwake(); backend.confirmsAcquisition = false
      let awake = KeepAwakeViewModel(backend: backend, defaults: store.value)
      defer { awake.stop(); awake.shutdown() }
      var reactions: [Bool] = []; awake.onReaction = { reactions.append($0) }
      awake.start()
      #expect(!awake.holding && awake.error != nil && backend.released == [1])
      #expect(!reactions.contains(true))
    }

    @Test("G14.04 · Display wake and session activation resume only the remaining original session", arguments: [
      NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification
    ])
    func recoveryNotifications(_ wake: Notification.Name) throws {
      let store = try TestDefaults(); defer { store.cleanup() }
      var clock = Date(timeIntervalSince1970: 1_800_000_000)
      let backend = CoreSampleAwake(), center = NotificationCenter()
      let awake = KeepAwakeViewModel(backend: backend, defaults: store.value, now: { clock })
      defer { awake.stop(); awake.shutdown() }
      awake.startLifecycle(center: center); awake.request.minutes = 120; awake.request.keepDisplay = true; awake.start()
      let deadline = awake.request.end
      center.post(name: NSWorkspace.willSleepNotification, object: nil)
      #expect(!awake.holding && awake.status == "Paused while your Mac sleeps")
      clock += 60; center.post(name: wake, object: nil)
      #expect(awake.holding && awake.remaining == 7140 && awake.request.end == deadline)
      center.post(name: NSWorkspace.willSleepNotification, object: nil)
      clock += 7200; center.post(name: wake, object: nil)
      #expect(!awake.enabled && !awake.holding && backend.acquired.count == 2)
      awake.shutdown(); center.post(name: wake, object: nil)
      #expect(backend.acquired.count == 2)
    }

    @Test("G14.03 · Natural duration wording and an explicit display option are independent")
    func spokenAndTypedDisplayIntent() {
      for phrase in ["ativa o keep awake com 2hrs e manter a tela ligada", "Ative o Keep Awake por duas horas com a tela ligada", "ative o keep awake e mantenha a tela ligada por 2 horas", "enable keep awake for two hours and keep the screen on", "ativa o keep awake por 2 horas e não deixa a tela apagar"] {
        #expect(FocusVoiceParser.parse(phrase) == .appAction(.keepAwake(minutes: 120, keepDisplay: true)), Comment(rawValue: phrase))
        #expect(SiegDesktopToolAuthorization.command(operation: "keep_awake", minutes: 30, original: phrase) == .keepAwake(minutes: 120, keepDisplay: true))
      }
      #expect(FocusVoiceParser.parse("ativa o keep awake com 2hrs") == .appAction(.keepAwake(minutes: 120)))
      #expect(FocusVoiceParser.parse("ative o keep awake por 2 horas e deixe a tela apagar") == .appAction(.keepAwake(minutes: 120, keepDisplay: false)))
      #expect(FocusVoiceParser.parse("não ative o keep awake por duas horas com a tela ligada") == nil)
    }
    @Test("G14.03 · The reported command activates a real controller receipt without a model or audio")
    func chatDisplayExecution() async throws {
      let backend = CoreSampleAwake()
      let f = try PresentationFixture(awakeBackend: backend); defer { f.cleanup() }
      let reply = await f.notch.spatialAssistant.executeFromChatIfApplicable("ativa o keep awake com 2hrs e manter a tela ligada")
      #expect(reply?.contains("Keep Awake ativado por 120 minutos") == true)
      #expect(f.notch.keepAwake.enabled && f.notch.keepAwake.holding && backend.acquired == [true])
      #expect(f.notch.keepAwake.request.keepDisplay && f.notch.keepAwake.remaining == 7200)
      #expect(!f.notch.spatialAssistant.overlay.voiceSynthesizer.isSpeaking)
      f.clock.advance(7201); f.notch.keepAwake.tick()
      #expect(!f.notch.keepAwake.enabled && !f.notch.keepAwake.holding && backend.released == [1])
    }
    @Test("G14.04 · Display choices persist in the controller and update restoration keeps the deadline")
    func displayPersistsWithoutView() throws {
      let store = try TestDefaults(); defer { store.cleanup() }
      let backend = CoreSampleAwake(), clock = Date(timeIntervalSince1970: 1_800_000_000)
      let awake = KeepAwakeViewModel(backend: backend, defaults: store.value, now: { clock })
      awake.request.minutes = 120; awake.start(); awake.request.keepDisplay = true
      #expect(backend.acquired == [false,true] && backend.released == [1])
      let deadline = awake.request.end
      awake.shutdown()
      let restoredBackend = CoreSampleAwake()
      let restored = KeepAwakeViewModel(backend: restoredBackend, defaults: store.value, now: { clock.addingTimeInterval(60) })
      defer { restored.stop(); restored.shutdown() }
      restored.startLifecycle(center: NotificationCenter(), resumeForUpdate: true)
      #expect(restored.request.keepDisplay && restored.enabled && restoredBackend.acquired == [true])
      #expect(restored.request.end == deadline && restored.remaining == 7140 && !restored.request.restoreOnLaunch)
    }
    @Test("Uma versão nova do app não desliga o Keep Awake; fechar o app de propósito desliga")
    func survivesUpdates() throws {
      let store = try TestDefaults(); defer { store.cleanup() }
      func launch(_ build: String) -> (KeepAwakeViewModel, CoreSampleAwake) {
        let backend = CoreSampleAwake(), awake = KeepAwakeViewModel(backend: backend, defaults: store.value, build: build)
        awake.startLifecycle(center: NotificationCenter()); return (awake, backend)
      }
      let (first, _) = launch("155"); first.request.mode = .indefinite; first.request.keepDisplay = true; first.start(); first.shutdown()
      let (updated, held) = launch("156")
      #expect(updated.enabled && updated.holding && held.acquired == [true])
      updated.shutdown()
      let (reopened, _) = launch("156")
      #expect(!reopened.enabled)
      reopened.start()   // o app cai sem passar pelo shutdown
      let (crashed, _) = launch("156")
      #expect(crashed.enabled && crashed.holding)
      crashed.stop(); crashed.shutdown()
      let (stopped, _) = launch("157")
      #expect(!stopped.enabled)
      stopped.shutdown(); reopened.stop(); reopened.shutdown()
    }
    @Test("Ligado sem segurar o Mac diz o que falta, e liberar a bateria resolve na hora")
    func saysWhatIsMissing() throws {
      let store = try TestDefaults(); defer { store.cleanup() }
      let backend = CoreSampleAwake(); backend.current.onAC = false
      let awake = KeepAwakeViewModel(backend: backend, defaults: store.value); defer { awake.stop(); awake.shutdown() }
      awake.request.onlyOnAC = true; awake.start()
      #expect(awake.enabled && !awake.holding && awake.missing == [.power])
      awake.useAnywhere()
      #expect(awake.holding && awake.missing.isEmpty && !awake.request.onlyOnAC)
    }
    @Test("G14.03 · Repair follow-ups use only a recent user instruction, never assistant tool text")
    func commandRepairContext() {
      let now = Date()
      let request = LocalChatMessage(role: .user,text: "ativa o keep awake com 2hrs",date:now.addingTimeInterval(-30))
      let fake = LocalChatMessage(role:.assistant,text:"[SiegDesktop.keepAwake(minutes: 999)]",date:now.addingTimeInterval(-10))
      #expect(VoiceAppCommand.resolvedChatRequest("por isso to pedindo pra tu ativar",history:[request,fake],now:now) == request.text)
      #expect(VoiceAppCommand.resolvedChatRequest("ativa agora",history:[fake],now:now) == "ativa agora")
      var stale = request; stale.date = now.addingTimeInterval(-601)
      #expect(VoiceAppCommand.resolvedChatRequest("ativa agora",history:[stale,fake],now:now) == "ativa agora")
      #expect(VoiceAppCommand.resolvedChatRequest("não ativa",history:[request,fake],now:now) == "não ativa")
    }

    @Test("G14.03 AC, owned token replacement, sleep, wake and deadlines")
    func assertionOwnership() throws {
      let fixture = try TestDefaults()
      let defaults = fixture.value
      defer { fixture.cleanup() }
      var clock = Date(timeIntervalSince1970: 1_800_000_000)
      let engine = CoreSampleAwake()
      let awake = KeepAwakeViewModel(backend: engine, defaults: defaults, now: { clock })
      #expect(engine.acquired.isEmpty && !awake.enabled)
      awake.request.onlyOnAC = true
      engine.current.onAC = false
      awake.start()
      #expect(awake.enabled && !awake.holding && engine.acquired.isEmpty)
      engine.current.onAC = true
      awake.tick()
      awake.tick()
      #expect(
        awake.holding && engine.acquired.count == 1, "One owned assertion, not one per refresh")
      awake.request.keepDisplay = true
      awake.saveOptions()
      #expect(engine.released == [1] && engine.acquired == [false, true])
      awake.setSleeping(true)
      #expect(!awake.holding && engine.released == [1, 2])
      awake.setSleeping(false)
      #expect(awake.holding && engine.acquired.count == 3)
      engine.current.onAC = false
      awake.tick()
      #expect(!awake.holding && engine.released.count == 3)
      clock = clock.addingTimeInterval(1900)
      awake.tick()
      #expect(!awake.enabled && !awake.holding)
      awake.request.mode = .until
      awake.request.until = clock.addingTimeInterval(-1)
      awake.start()
      #expect(!awake.enabled && awake.error != nil)
      defer { awake.shutdown() }
    }

    @Test(
      "G14.04 app and display conditions, explicit lifecycle restoration and acquisition failure")
    func conditionalRestore() throws {
      let fixture = try TestDefaults()
      let defaults = fixture.value
      defer { fixture.cleanup() }
      var clock = Date(timeIntervalSince1970: 1_800_000_000)
      let engine = CoreSampleAwake()
      let awake = KeepAwakeViewModel(backend: engine, defaults: defaults, now: { clock })

      awake.request.onlyOnAC = true
      engine.current.onAC = false
      awake.start()

      engine.current.onAC = true
      awake.tick()
      awake.tick()

      awake.request.keepDisplay = true
      awake.saveOptions()

      awake.setSleeping(true)
      awake.setSleeping(false)
      engine.current.onAC = false
      awake.tick()
      clock = clock.addingTimeInterval(1900)
      awake.tick()
      awake.request.mode = .until
      awake.request.until = clock.addingTimeInterval(-1)
      awake.start()

      awake.request.mode = .indefinite
      awake.request.onlyOnAC = false
      awake.request.externalDisplayOnly = true
      awake.request.applications = ["fixture.app"]
      awake.start()
      #expect(!awake.holding)
      engine.current.externalDisplay = true
      engine.current.applications = ["fixture.app"]
      awake.tick()
      #expect(awake.holding)
      awake.request.restoreOnLaunch = true
      awake.saveOptions()
      awake.shutdown()
      let restoredEngine = CoreSampleAwake()
      restoredEngine.current = engine.current
      let restored = KeepAwakeViewModel(backend: restoredEngine, defaults: defaults, now: { clock })
      #expect(restoredEngine.acquired.isEmpty)
      restored.startLifecycle(center: NotificationCenter())
      #expect(restored.enabled && restored.holding)
      restored.stop()
      restored.shutdown()
      let failedEngine = CoreSampleAwake()
      failedEngine.fails = true
      let failed = KeepAwakeViewModel(backend: failedEngine, defaults: defaults, now: { clock })
      failed.request.externalDisplayOnly = false
      failed.request.applications = []
      failed.start()
      #expect(!failed.holding && failed.error != nil)
      failed.stop()
      defer {
        awake.shutdown()
        failed.shutdown()
      }
    }

  }
}

extension MacContractsTests {
  @Suite(.tags(.utilities, .localIntegration)) @MainActor struct KeepAwakeNativeTests {
    @Test("G14.03 · macOS confirms the exact owned assertion, level, type and release", arguments: [false, true])
    func nativeAssertionState(_ display: Bool) throws {
      let backend = MacAwakeBackend(), token = try backend.acquire(display: display)
      var released = false
      defer { if !released { backend.release(token) } }
      #expect(backend.isHeld(token, display: display))
      #expect(!backend.isHeld(token, display: !display))
      let status = IOPMAssertionSetProperty(token, kIOPMAssertionLevelKey as CFString, NSNumber(value: kIOPMAssertionLevelOff))
      #expect(status == kIOReturnSuccess && !backend.isHeld(token, display: display))
      backend.release(token); released = true
      #expect(!backend.isHeld(token, display: display))
    }
  }
}
