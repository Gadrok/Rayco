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
        if !Entorno.modoDemo {
            Fondo.registrar()
            Fondo.programar()
        }
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}

/// Dependencias del `Store`: las reales, las de demostración (capturas) o las de las pruebas.
struct Entorno {
    var defaults: UserDefaults
    var crearServicio: (Grupo) -> ServicioTomas
    var centro: CentroNotificaciones
    var reloj: () -> Date = Date.init
    var esDemo = false
    /// Vigilar cambios de día, zona horaria y red (no en las pruebas).
    var vigilarSistema = true

    /// Se activa al lanzar la app con el argumento "-demo YES" (solo en el simulador, para las capturas).
    static var modoDemo: Bool { UserDefaults.standard.bool(forKey: "demo") }
    /// Pantalla inicial pedida con "-pantalla" (hoy, calendario, dia, ajustes) para las capturas.
    static var pantallaInicial: String? { UserDefaults.standard.string(forKey: "pantalla") }

    static var actual: Entorno {
        modoDemo ? Demo.entorno() : .real
    }

    static let real = Entorno(defaults: .standard,
                              crearServicio: { Firestore(grupo: $0) },
                              centro: CentroSistema())
}

/// Refresco en segundo plano: iOS despierta la app de vez en cuando (no en hora exacta)
/// para enviar cambios pendientes, comprobar si la pareja ha marcado tomas, avisar
/// y anular recordatorios ya cumplidos.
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
        let cierre = FinalTarea(tarea)
        let trabajo = Task { @MainActor in
            await Store.shared.sincronizar(completo: false)
            cierre.terminar(correcto: !Task.isCancelled)
        }
        tarea.expirationHandler = {
            trabajo.cancel()
            cierre.terminar(correcto: false)
        }
    }
}

/// Garantiza que se avisa a iOS del final de la tarea una sola vez.
private final class FinalTarea: @unchecked Sendable {
    private let tarea: BGTask
    private let cerrojo = NSLock()
    private var terminada = false

    init(_ tarea: BGTask) { self.tarea = tarea }

    func terminar(correcto: Bool) {
        cerrojo.lock()
        defer { cerrojo.unlock() }
        guard !terminada else { return }
        terminada = true
        tarea.setTaskCompleted(success: correcto)
    }
}
