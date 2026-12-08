import BackgroundTasks
import Foundation

/// Lets iOS continue the photo analysis (people, quality, duplicates) while the app is closed (typically overnight on the charger).
enum BackgroundScan {
    nonisolated static let identifier = "com.deploykat.memori.scan"

    /// Nonisolated: iOS calls the launch handler on a background queue (a main-actor closure would trap).
    nonisolated static func register(people: PeopleScanner) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            nonisolated(unsafe) let task = task
            let work = Task { @MainActor in
                await people.scan()
                task.setTaskCompleted(success: !Task.isCancelled)
                if !people.isComplete { schedule() }
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    nonisolated static func schedule() {
        let request = BGProcessingTaskRequest(identifier: identifier)
        request.requiresExternalPower = true
        request.requiresNetworkConnectivity = false
        try? BGTaskScheduler.shared.submit(request)
    }
}
