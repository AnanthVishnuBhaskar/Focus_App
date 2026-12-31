import Foundation

#if canImport(UserNotifications)
import UserNotifications

/// Lets a reminder appear while the app itself is open.
///
/// iOS suppresses the banner for a notification whose app is frontmost, on the
/// reasoning that you are already looking at it. For most apps that is right.
/// Here it is exactly wrong: the first thing anyone does with this app is
/// declare a session a few minutes out and then watch to see whether the
/// reminder arrives. Without this they see nothing and conclude the reminder
/// never fired.
///
/// It also matters in use. The reminder's whole job is to interrupt — being
/// inside this app is not a reason to withhold it, and the person who is
/// looking at their schedule is precisely the one who meant to be told.
public final class ForegroundNotifications: NSObject, UNUserNotificationCenterDelegate {

    /// The centre holds its delegate weakly, so something has to keep this
    /// alive for the life of the app.
    public static let shared = ForegroundNotifications()

    private override init() { super.init() }

    public func install(on center: UNUserNotificationCenter = .current()) {
        center.delegate = self
    }

    /// The completion-handler form rather than the `async` one: both exist, and
    /// only this one compiles the same way whichever Swift language mode the
    /// app target happens to be built in.
    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // .list as well as .banner, so a reminder that arrives while the phone
        // is face down is still in Notification Center afterwards.
        completionHandler([.banner, .sound, .list])
    }
}
#endif
