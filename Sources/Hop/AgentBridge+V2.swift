import Foundation
import HopCore

extension AgentBridge {
    /// Runs one confirmed request through the verb catalog. The catalog owns
    /// every verb's schema and handler, so this is the only place the
    /// confirmed protocol dispatches — there is no second switch.
    func performConfirmed(_ request: AgentRequestV2, on model: AppModel) -> AgentResultV2 {
        if case .audio = request.command {
            return .rejected("audio_requires_deferred_execution")
        }
        let catalog = verbCatalog ?? AppAgentVerbCatalog(model: model, bridge: self)
        if verbCatalog == nil { verbCatalog = catalog }
        return catalog.dispatch(request, on: model)
    }
}
