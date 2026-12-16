import BackgroundTasks
import SwiftUI
import UIKit
import UserNotifications

@main
struct PastillasRaycoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = Store.shared

    var body: some Scene {
        WindowGroup {
            RaizView()
                .environmentObject(store)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Fondo.registrar()
        Fondo.programar()
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}

/// Refresco en segundo plano: iOS despierta la app de vez en cuando (no en hora exacta)
/// para comprobar si la pareja ha marcado tomas, avisar y anular recordatorios ya cumplidos.
enum Fondo {
    static let identificador = "es.fjhr.rayco.refresco"

    static func registrar() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identificador, using: nil) { tarea in
            guard let tarea = tarea as? BGAppRefreshTask else {
                tarea.setTaskCompleted(success: false)
                return
            }
            ejecutar(tarea)
        }
    }

    static func programar() {
        let peticion = BGAppRefreshTaskRequest(identifier: identificador)
        peticion.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(peticion)
    }

    private static func ejecutar(_ tarea: BGAppRefreshTask) {
        programar()
        let trabajo = Task { @MainActor in
            await Store.shared.refrescar(completo: false)
            tarea.setTaskCompleted(success: true)
        }
        tarea.expirationHandler = {
            trabajo.cancel()
        }
    }
}
