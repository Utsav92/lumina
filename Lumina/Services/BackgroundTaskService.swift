import Foundation
#if os(iOS)
import BackgroundTasks
#endif

/// Schedules opportunistic analysis. iOS decides if and when this runs.
enum BackgroundTaskService {
    static let identifier = "app.lumina.photos.analysis"

    /// Must be called before the app finishes launching.
    @MainActor static func register(model: AppModel?) {
        #if os(iOS)
        guard let model, !model.deps.config.isDemo else { return }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            let box = SendableBox(task)
            MainActor.assumeIsolated {
                let work = Task { @MainActor in
                    await model.bootstrap()
                    await model.cancelAnalysis()
                    await model.analyze()
                    box.value.setTaskCompleted(success: !Task.isCancelled)
                    schedule(enabled: model.prefs.backgroundProcessingEnabled, chargingOnly: model.defaults.object(forKey: "chargingOnly") as? Bool ?? true)
                }
                box.value.expirationHandler = { work.cancel() }
            }
        }
        #endif
    }

    @MainActor static func schedule(enabled: Bool, chargingOnly: Bool) {
        #if os(iOS)
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        guard enabled else { return }
        let req = BGProcessingTaskRequest(identifier: identifier)
        req.requiresExternalPower = chargingOnly
        req.requiresNetworkConnectivity = false
        req.earliestBeginDate = .now.addingTimeInterval(15 * 60)
        do { try BGTaskScheduler.shared.submit(req) } catch {
            Log.index.notice("Background task not scheduled: \(error.localizedDescription, privacy: .public)")
        }
        #endif
    }
}
