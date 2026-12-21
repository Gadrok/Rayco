import Foundation

/// Resultado de una escritura en Firestore.
enum ResultadoEscritura: Equatable {
    /// Se ha guardado. `actualizada` es la marca de tiempo del documento (si la hay).
    case hecho(actualizada: String?)
    /// Otra persona se ha adelantado: la toma ya existía, o ha cambiado desde que la leímos.
    case conflicto
}

/// Acceso a las tomas compartidas. La implementación real es `Firestore`; las pruebas usan una falsa.
protocol ServicioTomas {
    /// Todas las tomas con fecha igual o posterior a `fecha` (yyyy-MM-dd).
    func tomas(desde fecha: String) async throws -> [Toma]
    /// Crea la toma solo si no existe (no pisa la de la otra persona).
    func crear(_ toma: Toma) async throws -> ResultadoEscritura
    /// Borra la toma. Si se indica `actualizada`, solo la borra si nadie la ha cambiado desde entonces.
    func borrar(clave: String, actualizada: String?) async throws -> ResultadoEscritura
}

enum ErrorSync: LocalizedError, Equatable {
    case sinConexion
    case datos
    case servidor(codigo: Int, estado: String, mensaje: String)

    var errorDescription: String? {
        switch self {
        case .sinConexion:
            return "Sin conexión a internet."
        case .datos:
            return "Firebase ha enviado una respuesta que no se entiende."
        case let .servidor(codigo, _, mensaje):
            let detalle = mensaje.isEmpty ? "" : " (\(mensaje))"
            switch codigo {
            case 0:
                return "El ID del proyecto no es válido."
            case 403:
                return "Firebase ha denegado el acceso. Revisa que las reglas de Firestore estén publicadas tal como indica el README.\(detalle)"
            case 404:
                return "No existe ese proyecto o no tiene creada la base de datos Firestore. Revisa el ID del proyecto.\(detalle)"
            case 429:
                return "Se ha superado la cuota gratuita de Firebase. Volverá a funcionar en unas horas.\(detalle)"
            default:
                return "Error \(codigo) de Firebase.\(detalle)"
            }
        }
    }

    /// La escritura no se ha hecho porque alguien se ha adelantado (precondición no cumplida).
    var esConflicto: Bool {
        guard case let .servidor(codigo, estado, mensaje) = self else { return false }
        if ["FAILED_PRECONDITION", "ALREADY_EXISTS", "ABORTED"].contains(estado) { return true }
        // "No document to update: projects/...": el documento ya no existe. No confundir con
        // un proyecto o una base de datos inexistentes, que también devuelven 404 con otro mensaje.
        return codigo == 404 && estado == "NOT_FOUND" && mensaje.lowercased().contains("no document")
    }

    /// Reintentar la misma escritura no la arreglaría (datos rechazados por Firebase).
    var esDefinitivo: Bool {
        guard !esConflicto, case let .servidor(codigo, _, _) = self else { return false }
        return codigo == 400 || codigo == 413
    }
}

/// Cliente mínimo de la API REST de Firestore (sin SDK ni dependencias).
/// Ruta de datos: hogares/{clave secreta}/tomas/{fecha_turno_medicamento}
struct Firestore: ServicioTomas {
    let grupo: Grupo
    var sesion: URLSession = Firestore.sesionPorDefecto

    private var raiz: String { "projects/\(grupo.proyecto)/databases/(default)/documents" }
    private var hogar: String { "\(raiz)/hogares/\(grupo.secreto)" }
    private static let servidor = "https://firestore.googleapis.com/v1/"

    static let sesionPorDefecto: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 15
        c.waitsForConnectivity = false
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil
        return URLSession(configuration: c)
    }()

    // MARK: Lectura

    func tomas(desde fecha: String) async throws -> [Toma] {
        let datos = try await enviar(ruta: "\(hogar):runQuery", cuerpo: Firestore.consulta(desde: fecha))
        return try Firestore.tomas(deRespuesta: datos)
    }

    // MARK: Escritura

    func crear(_ toma: Toma) async throws -> ResultadoEscritura {
        let escritura: [String: Any] = [
            "update": ["name": "\(hogar)/tomas/\(toma.id)", "fields": Firestore.campos(toma)],
            "currentDocument": ["exists": false]
        ]
        return try await confirmar(escritura)
    }

    func borrar(clave: String, actualizada: String?) async throws -> ResultadoEscritura {
        var escritura: [String: Any] = ["delete": "\(hogar)/tomas/\(clave)"]
        if let actualizada {
            escritura["currentDocument"] = ["updateTime": actualizada]
        }
        return try await confirmar(escritura)
    }

    private func confirmar(_ escritura: [String: Any]) async throws -> ResultadoEscritura {
        do {
            let datos = try await enviar(ruta: "\(raiz):commit", cuerpo: ["writes": [escritura]])
            return .hecho(actualizada: Firestore.updateTime(deCommit: datos))
        } catch let error as ErrorSync where error.esConflicto {
            return .conflicto
        }
    }

    // MARK: Red

    private func enviar(ruta: String, cuerpo: [String: Any]) async throws -> Data {
        guard let url = URL(string: Firestore.servidor + ruta) else {
            throw ErrorSync.servidor(codigo: 0, estado: "", mensaje: "")
        }
        var peticion = URLRequest(url: url)
        peticion.httpMethod = "POST"
        peticion.setValue("application/json", forHTTPHeaderField: "Content-Type")
        peticion.httpBody = try JSONSerialization.data(withJSONObject: cuerpo)

        let resultado: (Data, URLResponse)
        do {
            resultado = try await sesion.data(for: peticion)
        } catch {
            throw ErrorSync.sinConexion
        }
        let (datos, respuesta) = resultado
        let codigo = (respuesta as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(codigo) else {
            throw Firestore.error(codigo: codigo, datos: datos)
        }
        return datos
    }

    // MARK: Conversión (estática para poder probarla)

    static func consulta(desde fecha: String) -> [String: Any] {
        [
            "structuredQuery": [
                "from": [["collectionId": "tomas"]],
                "where": [
                    "fieldFilter": [
                        "field": ["fieldPath": "fecha"],
                        "op": "GREATER_THAN_OR_EQUAL",
                        "value": ["stringValue": fecha]
                    ]
                ]
            ]
        ]
    }

    static func error(codigo: Int, datos: Data) -> ErrorSync {
        var estado = ""
        var mensaje = ""
        let json = try? JSONSerialization.jsonObject(with: datos)
        // runQuery puede devolver el error dentro de una lista.
        let objeto = (json as? [String: Any]) ?? (json as? [[String: Any]])?.first
        if let e = objeto?["error"] as? [String: Any] {
            estado = e["status"] as? String ?? ""
            mensaje = e["message"] as? String ?? ""
        }
        return .servidor(codigo: codigo, estado: estado, mensaje: mensaje)
    }

    static func tomas(deRespuesta datos: Data) throws -> [Toma] {
        guard let lista = (try? JSONSerialization.jsonObject(with: datos)) as? [[String: Any]] else {
            throw ErrorSync.datos
        }
        return lista.compactMap { elemento in
            (elemento["document"] as? [String: Any]).flatMap(toma(desde:))
        }
    }

    static func updateTime(deCommit datos: Data) -> String? {
        let json = (try? JSONSerialization.jsonObject(with: datos)) as? [String: Any]
        let resultados = json?["writeResults"] as? [[String: Any]]
        return resultados?.first?["updateTime"] as? String
    }

    static func campos(_ t: Toma) -> [String: Any] {
        [
            "fecha": ["stringValue": t.fecha],
            "turno": ["stringValue": t.turno.rawValue],
            "medicamento": ["stringValue": t.medicamento.rawValue],
            "dadoPor": ["stringValue": t.dadoPor],
            "hora": ["timestampValue": Fechas.aISO(t.hora ?? Date())]
        ]
    }

    static func toma(desde documento: [String: Any]) -> Toma? {
        guard let campos = documento["fields"] as? [String: Any] else { return nil }
        func texto(_ clave: String) -> String? {
            (campos[clave] as? [String: Any])?["stringValue"] as? String
        }
        guard let fecha = texto("fecha"),
              let turno = texto("turno").flatMap(Turno.init(rawValue:)),
              let med = texto("medicamento").flatMap(Medicamento.init(rawValue:))
        else { return nil }
        let horaTexto = (campos["hora"] as? [String: Any])?["timestampValue"] as? String
        let quien = texto("dadoPor").flatMap { $0.isEmpty ? nil : $0 } ?? "?"
        return Toma(fecha: fecha, turno: turno, medicamento: med, dadoPor: quien,
                    hora: horaTexto.flatMap(Fechas.desdeISO),
                    actualizada: documento["updateTime"] as? String)
    }
}
