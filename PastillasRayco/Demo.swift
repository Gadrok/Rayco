import Foundation

/// Datos de ejemplo para las capturas de pantalla y las vistas previas.
/// Solo se usan si la app se lanza con "-demo YES"; nunca tocan Firebase ni los datos reales.
enum Demo {
    static let grupo = Grupo(proyecto: "rayco-demo", secreto: "DEMOdemoDEMOdemoDEMOdemoDEMOdemoDEMOdemo")

    static func entorno() -> Entorno {
        let nombreSuite = "es.fjhr.rayco.demo"
        let defaults = UserDefaults(suiteName: nombreSuite) ?? .standard
        defaults.removePersistentDomain(forName: nombreSuite)
        defaults.set("Fernando", forKey: Claves.nombre)
        defaults.set(grupo.codigo, forKey: Claves.grupo)
        defaults.set(true, forKey: Claves.esCreador)
        let servicio = ServicioDemo(tomas: tomas(ahora: Date()))
        return Entorno(defaults: defaults,
                       crearServicio: { _ in servicio },
                       centro: CentroNulo(),
                       esDemo: true,
                       vigilarSistema: false)
    }

    /// Dos semanas de tomas: casi todo dado, con algún hueco, y hoy a medias.
    static func tomas(ahora: Date, calendario cal: Calendar = Fechas.calendario) -> [Toma] {
        var resultado: [Toma] = []
        let hoy = Fechas.hoy(ahora, calendario: cal)
        for offset in 0..<14 {
            guard let fecha = Fechas.dia(hoy, mas: -offset, calendario: cal) else { continue }
            for (n, turno) in Turno.allCases.enumerated() {
                if offset == 0 && turno == .noche { continue }
                if offset == 3 && turno == .noche { continue }
                for (i, med) in turno.medicamentos.enumerated() {
                    if (offset == 0 || offset == 5) && turno == .mediodia && i > 0 { continue }
                    let persona: String
                    if offset == 0 {
                        persona = turno == .manana ? "Maite" : "Fernando"
                    } else {
                        persona = (offset + n) % 2 == 0 ? "Maite" : "Fernando"
                    }
                    let hora = Fechas.fechaHora(dia: fecha, minutos: turno.minutosPorDefecto + 4, calendario: cal)
                    resultado.append(Toma(fecha: fecha, turno: turno, medicamento: med, dadoPor: persona,
                                          hora: hora, actualizada: "demo"))
                }
            }
        }
        return resultado
    }
}

/// Servicio en memoria con el mismo comportamiento que Firestore (incluidos los conflictos).
actor ServicioDemo: ServicioTomas {
    private var datos: [String: Toma]

    init(tomas: [Toma]) {
        datos = Dictionary(tomas.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    func tomas(desde fecha: String) async throws -> [Toma] {
        datos.values.filter { $0.fecha >= fecha }
    }

    func crear(_ toma: Toma) async throws -> ResultadoEscritura {
        if datos[toma.id] != nil { return .conflicto }
        var t = toma
        t.actualizada = UUID().uuidString
        datos[toma.id] = t
        return .hecho(actualizada: t.actualizada)
    }

    func borrar(clave: String, actualizada: String?) async throws -> ResultadoEscritura {
        if let actualizada, datos[clave]?.actualizada != actualizada { return .conflicto }
        datos[clave] = nil
        return .hecho(actualizada: nil)
    }
}
