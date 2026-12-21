import Foundation
import UserNotifications

/// Un recordatorio que debe quedar programado.
struct AvisoPlanificado: Equatable {
    let id: String
    let fecha: Date
    let titulo: String
    let cuerpo: String
}

/// Un aviso inmediato de tomas registradas por la otra persona.
struct AvisoAjeno: Equatable {
    let titulo: String
    let cuerpo: String
}

/// Cálculo de los avisos (sin efectos, para poder probarlo).
enum PlanAvisos {
    static let prefijo = "recordatorio_"
    /// Días programados por adelantado. Con 3 turnos y segundo aviso son 60 avisos (iOS admite 64).
    static let dias = 10
    /// Las tomas ajenas más antiguas que esto no se avisan (por ejemplo, tras días sin abrir la app).
    static let antiguedadMaxima: TimeInterval = 6 * 3600

    static func id(fecha: String, turno: Turno, segundo: Bool) -> String {
        "\(prefijo)\(fecha)_\(turno.rawValue)_\(segundo ? 2 : 1)"
    }

    /// Recordatorios de los próximos días, omitiendo los turnos ya completos y las horas pasadas.
    static func planificar(tomas: [String: Toma], ahora: Date, ajustes: Ajustes,
                           calendario cal: Calendar = Fechas.calendario) -> [AvisoPlanificado] {
        guard ajustes.recordatoriosActivos else { return [] }
        var resultado: [AvisoPlanificado] = []
        for dia in (0..<dias).compactMap({ Fechas.dia(Fechas.hoy(ahora, calendario: cal), mas: $0, calendario: cal) }) {
            for turno in Turno.allCases {
                let faltan = turno.medicamentos.filter {
                    tomas[Toma.clave(fecha: dia, turno: turno, medicamento: $0)] == nil
                }
                if faltan.isEmpty { continue }
                let minutos = ajustes.minutos(turno)
                var avisos: [(Int, Bool)] = [(minutos, false)]
                if ajustes.segundoAvisoActivo { avisos.append((minutos + 60, true)) }

                for (m, esSegundo) in avisos {
                    guard let disparo = Fechas.fechaHora(dia: dia, minutos: m, calendario: cal),
                          disparo > ahora else { continue }
                    let nombreTurno = turno.titulo.lowercased()
                    resultado.append(AvisoPlanificado(
                        id: id(fecha: dia, turno: turno, segundo: esSegundo),
                        fecha: disparo,
                        titulo: esSegundo ? "Siguen pendientes las pastillas de \(nombreTurno)"
                                          : "Pastillas de Rayco: \(nombreTurno)",
                        cuerpo: (esSegundo ? "Faltan " : "Toca darle ") + Texto.lista(faltan.map(\.nombre)) + "."
                    ))
                }
            }
        }
        return resultado
    }

    /// Recordatorios ya mostrados de turnos que ahora están completos (se retiran del centro de notificaciones).
    static func entregadosCumplidos(_ ids: [String], tomas: [String: Toma]) -> [String] {
        ids.filter { id in
            guard id.hasPrefix(prefijo) else { return false }
            let partes = id.dropFirst(prefijo.count).split(separator: "_")
            guard partes.count == 3, let turno = Turno(rawValue: String(partes[1])) else { return false }
            let fecha = String(partes[0])
            return turno.medicamentos.allSatisfy { tomas[Toma.clave(fecha: fecha, turno: turno, medicamento: $0)] != nil }
        }
    }

    /// Texto de los avisos de tomas de la otra persona, agrupadas por persona, día y turno.
    static func avisosAjenos(_ tomas: [Toma], ahora: Date, calendario cal: Calendar = Fechas.calendario) -> [AvisoAjeno] {
        let grupos = Dictionary(grouping: tomas) { "\($0.fecha)|\($0.turno.rawValue)|\($0.dadoPor)" }
        return grupos.keys.sorted().compactMap { clave in
            guard let grupo = grupos[clave], let primera = grupo.first else { return nil }
            let turno = primera.turno
            let todas = Set(grupo.map(\.medicamento)) == Set(turno.medicamentos)
            var cuando = turno.titulo.lowercased()
            if primera.fecha != Fechas.hoy(ahora, calendario: cal) {
                cuando += " (\(Fechas.diaLegible(primera.fecha, ahora: ahora, calendario: cal).lowercased()))"
            }
            let titulo = todas ? "\(primera.dadoPor) ha dado las pastillas de \(cuando)"
                               : "\(primera.dadoPor) ha dado pastillas de \(cuando)"
            let meds = turno.medicamentos.filter { m in grupo.contains { $0.medicamento == m } }
            var cuerpo = Texto.lista(meds.map(\.nombre))
            if let hora = grupo.compactMap(\.hora).max() {
                cuerpo += " a las " + Fechas.hora(hora, calendario: cal)
            }
            return AvisoAjeno(titulo: titulo, cuerpo: cuerpo + ".")
        }
    }
}

// MARK: - Centro de notificaciones

/// Lo que la app necesita del centro de notificaciones de iOS (las pruebas usan uno falso).
protocol CentroNotificaciones: AnyObject {
    func idsPendientes() async -> [String]
    func idsEntregados() async -> [String]
    func quitarPendientes(_ ids: [String])
    func quitarEntregados(_ ids: [String])
    func programar(id: String, titulo: String, cuerpo: String, hilo: String, fecha: Date?) async
    func permiso() async -> UNAuthorizationStatus
    func pedirPermiso() async
}

final class CentroSistema: CentroNotificaciones {
    private var centro: UNUserNotificationCenter { .current() }

    func idsPendientes() async -> [String] {
        await centro.pendingNotificationRequests().map(\.identifier)
    }

    func idsEntregados() async -> [String] {
        await centro.deliveredNotifications().map(\.request.identifier)
    }

    func quitarPendientes(_ ids: [String]) {
        centro.removePendingNotificationRequests(withIdentifiers: ids)
    }

    func quitarEntregados(_ ids: [String]) {
        centro.removeDeliveredNotifications(withIdentifiers: ids)
    }

    func programar(id: String, titulo: String, cuerpo: String, hilo: String, fecha: Date?) async {
        let contenido = UNMutableNotificationContent()
        contenido.title = titulo
        contenido.body = cuerpo
        contenido.sound = .default
        contenido.threadIdentifier = hilo
        var disparo: UNNotificationTrigger?
        if let fecha {
            let comps = Fechas.calendario.dateComponents([.year, .month, .day, .hour, .minute], from: fecha)
            disparo = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        }
        try? await centro.add(UNNotificationRequest(identifier: id, content: contenido, trigger: disparo))
    }

    func permiso() async -> UNAuthorizationStatus {
        await centro.notificationSettings().authorizationStatus
    }

    func pedirPermiso() async {
        _ = try? await centro.requestAuthorization(options: [.alert, .sound])
    }
}

/// No hace nada: para el modo de demostración y las capturas.
final class CentroNulo: CentroNotificaciones {
    func idsPendientes() async -> [String] { [] }
    func idsEntregados() async -> [String] { [] }
    func quitarPendientes(_ ids: [String]) {}
    func quitarEntregados(_ ids: [String]) {}
    func programar(id: String, titulo: String, cuerpo: String, hilo: String, fecha: Date?) async {}
    func permiso() async -> UNAuthorizationStatus { .authorized }
    func pedirPermiso() async {}
}

// MARK: - Programador

/// Aplica los avisos en el centro de notificaciones, de uno en uno y siempre con el último estado:
/// si llegan varias peticiones seguidas, solo se aplica la más reciente.
@MainActor
final class ProgramadorAvisos {
    let centro: CentroNotificaciones
    private let ajustes: Ajustes
    private let reloj: () -> Date
    private var siguiente: [String: Toma]?
    private var tarea: Task<Void, Never>?

    init(centro: CentroNotificaciones, ajustes: Ajustes, reloj: @escaping () -> Date = Date.init) {
        self.centro = centro
        self.ajustes = ajustes
        self.reloj = reloj
    }

    func reprogramar(tomas: [String: Toma]) {
        siguiente = tomas
        guard tarea == nil else { return }
        tarea = Task {
            while let tomas = siguiente {
                siguiente = nil
                await aplicar(tomas)
            }
            tarea = nil
        }
    }

    /// Espera a que termine lo que esté en curso (lo usan las pruebas).
    func esperar() async {
        while let t = tarea { await t.value }
    }

    /// Anula todos los recordatorios (al desvincular el iPhone).
    func anularTodo() async {
        siguiente = nil
        await esperar()
        let pendientes = await centro.idsPendientes().filter { $0.hasPrefix(PlanAvisos.prefijo) }
        centro.quitarPendientes(pendientes)
    }

    func notificarAjenas(_ tomas: [Toma]) async {
        for aviso in PlanAvisos.avisosAjenos(tomas, ahora: reloj()) {
            await centro.programar(id: "toma_\(UUID().uuidString)", titulo: aviso.titulo,
                                   cuerpo: aviso.cuerpo, hilo: "tomas", fecha: nil)
        }
    }

    private func aplicar(_ tomas: [String: Toma]) async {
        let plan = PlanAvisos.planificar(tomas: tomas, ahora: reloj(), ajustes: ajustes)
        let antiguos = await centro.idsPendientes().filter { $0.hasPrefix(PlanAvisos.prefijo) }
        centro.quitarPendientes(antiguos)
        for aviso in plan {
            await centro.programar(id: aviso.id, titulo: aviso.titulo, cuerpo: aviso.cuerpo,
                                   hilo: "recordatorios", fecha: aviso.fecha)
        }
        let cumplidos = PlanAvisos.entregadosCumplidos(await centro.idsEntregados(), tomas: tomas)
        if !cumplidos.isEmpty { centro.quitarEntregados(cumplidos) }
    }
}
