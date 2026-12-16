import Foundation
import UserNotifications

/// Notificaciones locales: recordatorios por turno y aviso cuando la pareja marca una toma.
enum Avisos {
    private static let prefijoRecordatorio = "recordatorio_"
    private static let diasProgramados = 7

    static func pedirPermiso() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// Reprograma los recordatorios de los próximos días, omitiendo los turnos ya completos.
    static func reprogramar(tomas: [String: Toma]) {
        let centro = UNUserNotificationCenter.current()
        centro.getPendingNotificationRequests { pendientes in
            let antiguos = pendientes.map(\.identifier).filter { $0.hasPrefix(prefijoRecordatorio) }
            centro.removePendingNotificationRequests(withIdentifiers: antiguos)
            guard Ajustes.recordatoriosActivos else { return }

            let cal = Calendar.current
            let ahora = Date()
            let inicioHoy = cal.startOfDay(for: ahora)

            for offset in 0..<diasProgramados {
                guard let dia = cal.date(byAdding: .day, value: offset, to: inicioHoy) else { continue }
                let clave = Fechas.clave(de: dia)

                for turno in Turno.allCases {
                    let faltan = turno.medicamentos.filter {
                        tomas[Toma.clave(fecha: clave, turno: turno, medicamento: $0)] == nil
                    }
                    if faltan.isEmpty { continue }

                    let minutos = Ajustes.minutos(turno)
                    var avisos: [(Int, Bool)] = [(minutos, false)]
                    if Ajustes.segundoAvisoActivo { avisos.append((minutos + 60, true)) }

                    for (m, esSegundo) in avisos {
                        guard let disparo = cal.date(byAdding: .minute, value: m, to: dia), disparo > ahora else { continue }
                        let contenido = UNMutableNotificationContent()
                        contenido.title = esSegundo
                            ? "Siguen pendientes las pastillas de \(turno.titulo.lowercased())"
                            : "Pastillas de Rayco: \(turno.titulo.lowercased())"
                        contenido.body = "Toca darle " + lista(faltan.map(\.nombre)) + "."
                        contenido.sound = .default
                        contenido.threadIdentifier = "recordatorios"

                        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: disparo)
                        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                        let id = "\(prefijoRecordatorio)\(clave)_\(turno.rawValue)_\(esSegundo ? 2 : 1)"
                        centro.add(UNNotificationRequest(identifier: id, content: contenido, trigger: trigger))
                    }
                }
            }
        }
    }

    /// Aviso inmediato cuando la otra persona ha registrado tomas.
    static func notificarTomasAjenas(_ tomas: [Toma]) {
        let centro = UNUserNotificationCenter.current()
        let grupos = Dictionary(grouping: tomas) { "\($0.dadoPor)|\($0.fecha)|\($0.turno.rawValue)" }
        for (_, grupo) in grupos {
            guard let primera = grupo.first else { continue }
            let turno = primera.turno
            let todas = Set(grupo.map(\.medicamento)) == Set(turno.medicamentos)
            let contenido = UNMutableNotificationContent()
            contenido.title = todas
                ? "\(primera.dadoPor) ha dado las pastillas de \(turno.titulo.lowercased())"
                : "\(primera.dadoPor) ha dado pastillas de \(turno.titulo.lowercased())"
            let meds = turno.medicamentos.filter { m in grupo.contains { $0.medicamento == m } }
            contenido.body = lista(meds.map(\.nombre)) + " a las " + Fechas.hora(primera.hora) + "."
            contenido.sound = .default
            contenido.threadIdentifier = "tomas"
            centro.add(UNNotificationRequest(identifier: "toma_\(UUID().uuidString)", content: contenido, trigger: nil))
        }
    }

    static func lista(_ elementos: [String]) -> String {
        switch elementos.count {
        case 0: return ""
        case 1: return elementos[0]
        default: return elementos.dropLast().joined(separator: ", ") + " y " + elementos.last!
        }
    }
}
