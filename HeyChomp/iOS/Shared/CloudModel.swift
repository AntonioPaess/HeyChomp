#if canImport(FoundationModels)
import Foundation
import FoundationModels

/// O modelo da Apple no Private Cloud Compute, no iPhone e no Watch.
@available(iOS 27.0, watchOS 27.0, *)
enum CloudModel {
    /// Pronto e com uso sobrando.
    static var isReady: Bool {
        let model = PrivateCloudComputeLanguageModel()
        guard case .available = model.availability else { return false }
        if case .limitReached = model.quotaUsage.status { return false }
        return true
    }

    static func session(tools: [any Tool] = [], instructions: String) -> LanguageModelSession {
        LanguageModelSession(model: PrivateCloudComputeLanguageModel(), tools: tools, instructions: instructions)
    }

    /// Só problemas da nuvem. Recusa e cancelamento valem nos dois modelos.
    static func canRetryOnDevice(_ error: any Error) -> Bool { error is PrivateCloudComputeLanguageModel.Error }

    static func explain(_ error: any Error) -> String? {
        guard let error = error as? PrivateCloudComputeLanguageModel.Error else { return nil }
        switch error {
        case .quotaLimitReached: return tr("O limite de uso do modelo na nuvem da Apple acabou por agora. Tente mais tarde.", "The usage limit for Apple's cloud model is used up for now. Try again later.")
        case .networkFailure: return tr("Sem conexão com o modelo na nuvem da Apple. Confira a internet.", "Can't reach Apple's cloud model. Check your internet connection.")
        default: return tr("O modelo na nuvem da Apple não respondeu agora. Tente de novo.", "Apple's cloud model didn't respond. Try again.")
        }
    }
}
#endif
