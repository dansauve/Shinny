import BackgroundTasks
import Foundation
import ShinnyKit

/// Best effort: iOS decides when it runs. Reminders are rebuilt on every foreground refresh too.
enum BackgroundRefresh {
    static let identifier = "com.dansauve.Shinny.refresh"
    /// The feed rebuilds every 30 minutes from 6:00 to 23:00; an hour is plenty for reminders.
    static let interval: TimeInterval = 60 * 60

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: interval)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// The task's work: refresh the feed, rebuild reminders (posting any cancellations), and
    /// ask for the next run.
    @MainActor
    static func run(_ store: FeedStore, reminders: ReminderService) async {
        schedule()
        await store.refresh()
        await reminders.rebuild(store)
    }
}
