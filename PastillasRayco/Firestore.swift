import Foundation

struct ErrorApp: LocalizedError {
    let texto: String
    var errorDescription: String? { texto }
}

/// Cliente mínimo de la API REST de Firestore (sin SDK ni dependencias).
/// Ruta de datos: hogares/{clave secreta}/tomas/{fecha_turno_medicamento}
struct Firestore {
    let grupo: Grupo

    private var raiz: String { "projects/\(grupo.proyecto)/databases/(default)/documents" }
    private var hogar: String { "\(raiz)/hogares/\(grupo.secreto)" }
    private var servidor: String { "https://firestore.googleapis.com/v1/" }

    private static let sesion: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 15
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    // MARK: Lectura

    /// Todas las tomas con fecha igual o posterior a `fecha` (yyyy-MM-dd).
    func tomas(desde fecha: String) async throws -> [Toma] {
        let cuerpo: [String: Any] = [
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
        let datos = try await enviar(ruta: "\(hogar):runQuery", cuerpo: cuerpo)
        let json = (try JSONSerialization.jsonObject(with: datos)) as? [[String: Any]] ?? []
        return json.compactMap { elemento in
            (elemento["document"] as? [String: Any]).flatMap(Firestore.toma(desde:))
        }
    }

    // MARK: Escritura

    func guardar(_ tomas: [Toma]) async throws {
        let escrituras: [[String: Any]] = tomas.map { t in
            ["update": ["name": "\(hogar)/tomas/\(t.id)", "fields": Firestore.campos(t)]]
        }
        _ = try await enviar(ruta: "\(raiz):commit", cuerpo: ["writes": escrituras])
    }

    func borrar(claves: [String]) async throws {
        let escrituras: [[String: Any]] = claves.map { ["delete": "\(hogar)/tomas/\($0)"] }
        _ = try await enviar(ruta: "\(raiz):commit", cuerpo: ["writes": escrituras])
    }

    // MARK: Red

    private func enviar(ruta: String, cuerpo: [String: Any]) async throws -> Data {
        guard let url = URL(string: servidor + ruta) else {
            throw ErrorApp(texto: "El ID del proyecto no es válido.")
        }
        var peticion = URLRequest(url: url)
        peticion.httpMethod = "POST"
        peticion.setValue("application/json", forHTTPHeaderField: "Content-Type")
        peticion.httpBody = try JSONSerialization.data(withJSONObject: cuerpo)

        let resultado: (Data, URLResponse)
        do {
            resultado = try await Firestore.sesion.data(for: peticion)
        } catch {
            throw ErrorApp(texto: "Sin conexión a internet. Inténtalo de nuevo en unos segundos.")
        }
        let (datos, respuesta) = resultado

        let codigo = (respuesta as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(codigo) else {
            var detalle = ""
            if let j = (try? JSONSerialization.jsonObject(with: datos)) as? [String: Any],
               let e = j["error"] as? [String: Any], let m = e["message"] as? String {
                detalle = " (\(m))"
            }
            switch codigo {
            case 403:
                throw ErrorApp(texto: "Firebase ha denegado el acceso. Revisa que las reglas de Firestore estén publicadas tal como indica el LEEME.\(detalle)")
            case 404:
                throw ErrorApp(texto: "No existe ese proyecto o no tiene creada la base de datos Firestore. Revisa el ID del proyecto.\(detalle)")
            case 429:
                throw ErrorApp(texto: "Se ha superado la cuota gratuita diaria de Firebase. Mañana vuelve a funcionar.\(detalle)")
            default:
                throw ErrorApp(texto: "Error \(codigo) de Firebase.\(detalle)")
            }
        }
        return datos
    }

    // MARK: Conversión

    private static func campos(_ t: Toma) -> [String: Any] {
        [
            "fecha": ["stringValue": t.fecha],
            "turno": ["stringValue": t.turno.rawValue],
            "medicamento": ["stringValue": t.medicamento.rawValue],
            "dadoPor": ["stringValue": t.dadoPor],
            "hora": ["timestampValue": Fechas.aISO(t.hora)]
        ]
    }

    private static func toma(desde documento: [String: Any]) -> Toma? {
        guard let campos = documento["fields"] as? [String: Any] else { return nil }
        func texto(_ clave: String) -> String? {
            (campos[clave] as? [String: Any])?["stringValue"] as? String
        }
        guard let fecha = texto("fecha"),
              let turno = texto("turno").flatMap(Turno.init(rawValue:)),
              let med = texto("medicamento").flatMap(Medicamento.init(rawValue:))
        else { return nil }
        let horaTexto = (campos["hora"] as? [String: Any])?["timestampValue"] as? String
        let hora = horaTexto.flatMap(Fechas.desdeISO) ?? Date()
        return Toma(fecha: fecha, turno: turno, medicamento: med, dadoPor: texto("dadoPor") ?? "?", hora: hora)
    }
}
