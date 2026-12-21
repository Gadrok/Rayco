import Foundation
@testable import PastillasRayco
import Testing

/// Intercepta las peticiones HTTP para probar el cliente de Firestore sin red.
final class ProtocoloFalso: URLProtocol {
    nonisolated(unsafe) static var respuesta: (codigo: Int, cuerpo: String)?
    nonisolated(unsafe) static var ultimaPeticion: (url: String, cuerpo: [String: Any])?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var datos = request.httpBody ?? Data()
        if datos.isEmpty, let flujo = request.httpBodyStream {
            flujo.open()
            var bufer = [UInt8](repeating: 0, count: 4096)
            while flujo.hasBytesAvailable {
                let n = flujo.read(&bufer, maxLength: bufer.count)
                if n <= 0 { break }
                datos.append(bufer, count: n)
            }
            flujo.close()
        }
        let json = (try? JSONSerialization.jsonObject(with: datos)) as? [String: Any] ?? [:]
        ProtocoloFalso.ultimaPeticion = (request.url?.absoluteString ?? "", json)

        guard let respuesta = ProtocoloFalso.respuesta else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let http = HTTPURLResponse(url: request.url!, statusCode: respuesta.codigo, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(respuesta.cuerpo.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("Cliente de Firestore", .serialized)
struct FirestoreTests {
    let firestore: Firestore = {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [ProtocoloFalso.self]
        return Firestore(grupo: Demo.grupo, sesion: URLSession(configuration: c))
    }()

    func responder(_ codigo: Int, _ cuerpo: String) {
        ProtocoloFalso.respuesta = (codigo, cuerpo)
    }

    @Test("Crear una toma no pisa la existente y conserva la ruta y los campos de siempre")
    func crear() async throws {
        responder(200, #"{"writeResults":[{"updateTime":"2026-12-21T08:30:00.123456Z"}],"commitTime":"x"}"#)
        let t = toma("2026-12-21", .manana, .vetmedin, por: "Fernando", hora: Fechas.desdeISO("2026-12-21T08:30:00Z"))
        let r = try await firestore.crear(t)
        #expect(r == .hecho(actualizada: "2026-12-21T08:30:00.123456Z"))

        let peticion = try #require(ProtocoloFalso.ultimaPeticion)
        #expect(peticion.url == "https://firestore.googleapis.com/v1/projects/rayco-demo/databases/(default)/documents:commit")
        let escritura = try #require((peticion.cuerpo["writes"] as? [[String: Any]])?.first)
        #expect((escritura["currentDocument"] as? [String: Any])?["exists"] as? Bool == false)
        let update = try #require(escritura["update"] as? [String: Any])
        #expect(update["name"] as? String ==
                "projects/rayco-demo/databases/(default)/documents/hogares/\(Demo.grupo.secreto)/tomas/2026-12-21_manana_vetmedin")
        let campos = try #require(update["fields"] as? [String: [String: String]])
        #expect(Set(campos.keys) == ["fecha", "turno", "medicamento", "dadoPor", "hora"])
        #expect(campos["dadoPor"]?["stringValue"] == "Fernando")
        #expect(campos["hora"]?["timestampValue"] == "2026-12-21T08:30:00Z")
    }

    @Test("Si la toma ya existe, es un conflicto y no un error", arguments: [
        (400, "FAILED_PRECONDITION"), (409, "ALREADY_EXISTS")
    ])
    func crearConflicto(codigo: Int, estado: String) async throws {
        responder(codigo, #"{"error":{"code":\#(codigo),"message":"Document already exists","status":"\#(estado)"}}"#)
        #expect(try await firestore.crear(toma("2026-12-21", .manana, .vetmedin)) == .conflicto)
    }

    @Test("Borrar con la versión conocida")
    func borrar() async throws {
        responder(200, #"{"writeResults":[{}],"commitTime":"x"}"#)
        let r = try await firestore.borrar(clave: "2026-12-21_noche_libeo", actualizada: "v9")
        #expect(r == .hecho(actualizada: nil))
        let escritura = try #require((ProtocoloFalso.ultimaPeticion?.cuerpo["writes"] as? [[String: Any]])?.first)
        #expect((escritura["delete"] as? String)?.hasSuffix("/tomas/2026-12-21_noche_libeo") == true)
        #expect((escritura["currentDocument"] as? [String: Any])?["updateTime"] as? String == "v9")
    }

    @Test("Borrar algo que ha cambiado o ya no existe es un conflicto")
    func borrarConflicto() async throws {
        responder(400, #"{"error":{"code":400,"message":"the stored version does not match","status":"FAILED_PRECONDITION"}}"#)
        #expect(try await firestore.borrar(clave: "a", actualizada: "v1") == .conflicto)
        responder(404, #"{"error":{"code":404,"message":"No document to update: projects/x/databases/(default)/documents/y","status":"NOT_FOUND"}}"#)
        #expect(try await firestore.borrar(clave: "a", actualizada: "v1") == .conflicto)
    }

    @Test("Un proyecto inexistente no se confunde con un conflicto")
    func proyectoInexistente() async {
        responder(404, #"{"error":{"code":404,"message":"The database (default) does not exist for project x","status":"NOT_FOUND"}}"#)
        await #expect(throws: ErrorSync.self) { try await firestore.crear(toma("2026-12-21", .manana, .vetmedin)) }
    }

    @Test("Sin red, el error es «sin conexión»")
    func sinRed() async {
        ProtocoloFalso.respuesta = nil
        await #expect(throws: ErrorSync.sinConexion) { try await firestore.tomas(desde: "2026-12-21") }
    }

    @Test("Acceso denegado remite al README")
    func denegado() async {
        responder(403, #"{"error":{"code":403,"message":"Missing or insufficient permissions.","status":"PERMISSION_DENIED"}}"#)
        do {
            _ = try await firestore.tomas(desde: "2026-12-21")
            Issue.record("Debería haber fallado")
        } catch {
            #expect(error.localizedDescription.contains("README"))
            #expect((error as? ErrorSync)?.esDefinitivo == false)
        }
    }

    @Test("Lectura: tomas, marca de versión y documentos incompletos")
    func lectura() async throws {
        responder(200, """
        [
          {"document": {"name": "x/2026-12-21_manana_vetmedin", "updateTime": "2026-12-21T08:30:01.5Z",
            "fields": {"fecha": {"stringValue": "2026-12-21"}, "turno": {"stringValue": "manana"},
                       "medicamento": {"stringValue": "vetmedin"}, "dadoPor": {"stringValue": "Maite"},
                       "hora": {"timestampValue": "2026-12-21T08:30:00.999Z"}}}, "readTime": "x"},
          {"document": {"name": "x/sin_hora", "fields": {"fecha": {"stringValue": "2026-12-21"},
            "turno": {"stringValue": "noche"}, "medicamento": {"stringValue": "libeo"}, "dadoPor": {"stringValue": ""}}}},
          {"document": {"name": "x/rota", "fields": {"fecha": {"stringValue": "2026-12-21"}, "turno": {"stringValue": "cena"}}}},
          {"readTime": "x"}
        ]
        """)
        let tomas = try await firestore.tomas(desde: "2026-12-21")
        #expect(tomas.count == 2)
        let a = try #require(tomas.first { $0.turno == .manana })
        #expect(a.dadoPor == "Maite")
        #expect(a.actualizada == "2026-12-21T08:30:01.5Z")
        #expect(a.hora == Fechas.desdeISO("2026-12-21T08:30:00Z"))
        let b = try #require(tomas.first { $0.turno == .noche })
        #expect(b.hora == nil)
        #expect(b.dadoPor == "?")

        let filtro = ProtocoloFalso.ultimaPeticion?.cuerpo["structuredQuery"] as? [String: Any]
        #expect(filtro != nil)
        #expect(ProtocoloFalso.ultimaPeticion?.url.hasSuffix("/hogares/\(Demo.grupo.secreto):runQuery") == true)
    }
}
