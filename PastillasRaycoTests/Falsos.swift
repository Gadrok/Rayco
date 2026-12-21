import Foundation
@testable import PastillasRayco
import UserNotifications

/// Calendario fijo de Madrid para que las pruebas no dependan de la zona horaria del simulador.
func calendarioMadrid() -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Madrid")!
    c.locale = Locale(identifier: "es_ES")
    return c
}

/// "2026-03-29 08:30" en el calendario indicado.
func momento(_ texto: String, _ cal: Calendar = Fechas.calendario) -> Date {
    let partes = texto.split(whereSeparator: { $0 == "-" || $0 == " " || $0 == ":" }).compactMap { Int($0) }
    return cal.date(from: DateComponents(year: partes[0], month: partes[1], day: partes[2],
                                         hour: partes.count > 3 ? partes[3] : 0,
                                         minute: partes.count > 4 ? partes[4] : 0))!
}

func toma(_ fecha: String, _ turno: Turno, _ med: Medicamento, por: String = "Maite",
          hora: Date? = nil, actualizada: String? = "v1") -> Toma {
    Toma(fecha: fecha, turno: turno, medicamento: med, dadoPor: por,
         hora: hora ?? Fechas.fechaHora(dia: fecha, minutos: turno.minutosPorDefecto), actualizada: actualizada)
}

/// Servidor falso con el mismo comportamiento que Firestore (crear sin pisar, borrar con precondición).
actor ServicioFalso: ServicioTomas {
    var datos: [String: Toma] = [:]
    var sinConexion = false
    private(set) var lecturas = 0
    private(set) var escrituras = 0
    private var retener = false
    private var retenida: CheckedContinuation<Void, Never>?
    private var contador = 0

    init(_ tomas: [Toma] = []) {
        for t in tomas { datos[t.id] = t }
    }

    func poner(_ t: Toma) { datos[t.id] = t }
    func quitar(_ clave: String) { datos[clave] = nil }
    func cortarConexion(_ cortar: Bool) { sinConexion = cortar }

    /// La próxima lectura se queda esperando hasta `soltarLectura()`.
    func retenerSiguienteLectura() { retener = true }
    var lecturaRetenida: Bool { retenida != nil }
    func soltarLectura() {
        retenida?.resume()
        retenida = nil
    }

    func tomas(desde fecha: String) async throws -> [Toma] {
        lecturas += 1
        // Como en el servidor real, la foto de los datos se toma al recibir la petición.
        let foto = datos.values.filter { $0.fecha >= fecha }
        let fallar = sinConexion
        if retener {
            retener = false
            await withCheckedContinuation { retenida = $0 }
        }
        if fallar { throw ErrorSync.sinConexion }
        return foto
    }

    func crear(_ toma: Toma) async throws -> ResultadoEscritura {
        if sinConexion { throw ErrorSync.sinConexion }
        escrituras += 1
        if datos[toma.id] != nil { return .conflicto }
        contador += 1
        var t = toma
        t.actualizada = "s\(contador)"
        datos[t.id] = t
        return .hecho(actualizada: t.actualizada)
    }

    func borrar(clave: String, actualizada: String?) async throws -> ResultadoEscritura {
        if sinConexion { throw ErrorSync.sinConexion }
        escrituras += 1
        if let actualizada, datos[clave]?.actualizada != actualizada { return .conflicto }
        datos[clave] = nil
        return .hecho(actualizada: nil)
    }
}

final class CentroFalso: CentroNotificaciones {
    var pendientes: [String: Date] = [:]
    var entregados: [String] = []
    var inmediatos: [(titulo: String, cuerpo: String)] = []
    var estado: UNAuthorizationStatus = .authorized

    func idsPendientes() async -> [String] { Array(pendientes.keys) }
    func idsEntregados() async -> [String] { entregados }
    func quitarPendientes(_ ids: [String]) { ids.forEach { pendientes[$0] = nil } }
    func quitarEntregados(_ ids: [String]) { entregados.removeAll { ids.contains($0) } }
    func programar(id: String, titulo: String, cuerpo: String, hilo: String, fecha: Date?) async {
        if let fecha { pendientes[id] = fecha } else { inmediatos.append((titulo, cuerpo)) }
    }
    func permiso() async -> UNAuthorizationStatus { estado }
    func pedirPermiso() async {}

    var recordatorios: [String] {
        pendientes.keys.filter { $0.hasPrefix(PlanAvisos.prefijo) }.sorted()
    }
}

final class RelojFalso {
    var ahora: Date
    init(_ ahora: Date) { self.ahora = ahora }
}

struct Montaje {
    let store: Store
    let servicio: ServicioFalso
    let centro: CentroFalso
    let reloj: RelojFalso
    let defaults: UserDefaults
}

@MainActor
func montar(_ servicio: ServicioFalso = ServicioFalso(), ahora: Date = Date(), configurado: Bool = true,
            nombre: String = "Fernando", defaults: UserDefaults? = nil) -> Montaje {
    let d = defaults ?? UserDefaults(suiteName: "pruebas.\(UUID().uuidString)")!
    if configurado && defaults == nil {
        d.set(nombre, forKey: Claves.nombre)
        d.set(Demo.grupo.codigo, forKey: Claves.grupo)
    }
    let centro = CentroFalso()
    let reloj = RelojFalso(ahora)
    let entorno = Entorno(defaults: d, crearServicio: { _ in servicio }, centro: centro,
                          reloj: { reloj.ahora }, esDemo: false, vigilarSistema: false)
    return Montaje(store: Store(entorno: entorno), servicio: servicio, centro: centro, reloj: reloj, defaults: d)
}
