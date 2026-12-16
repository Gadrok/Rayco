import SwiftUI

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    enum Estado: Equatable {
        case sinConfigurar
        case listo
    }

    @Published private(set) var estado: Estado = .sinConfigurar
    @Published private(set) var grupo: Grupo?
    @Published private(set) var tomas: [String: Toma] = [:]
    @Published private(set) var ultimaSync: Date?
    @Published private(set) var trabajando = false
    @Published var avisoError: String?
    /// Código recibido por enlace rayco:// antes de configurar la app.
    @Published var codigoRecibido: String?

    private var api: Firestore?
    private var refrescando = false
    private let diasHistorial = 14

    init() {
        if let g = Grupo.guardado, !nombre.isEmpty {
            grupo = g
            api = Firestore(grupo: g)
            estado = .listo
        }
    }

    // MARK: Identidad local

    var nombre: String { UserDefaults.standard.string(forKey: "nombre") ?? "" }
    var esCreador: Bool { UserDefaults.standard.bool(forKey: "esCreador") }

    // MARK: Configuración

    /// Crea un grupo nuevo en el proyecto de Firebase indicado.
    func crear(nombre: String, proyecto: String) async {
        let p = proyecto.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard Grupo.esProyectoValido(p) else {
            avisoError = "El ID del proyecto solo puede tener minúsculas, números y guiones (por ejemplo rayco-pastillas-1a2b3)."
            return
        }
        await activar(nombre: nombre, grupo: Grupo.nuevo(proyecto: p), creador: true)
    }

    /// Se une al grupo con el código que ha enviado la pareja.
    func unirse(nombre: String, codigo: String) async {
        guard let g = Grupo(codigo: codigo) else {
            avisoError = "El código no es válido. Pide a tu pareja que te lo reenvíe desde Ajustes de la app."
            return
        }
        await activar(nombre: nombre, grupo: g, creador: false)
    }

    private func activar(nombre: String, grupo g: Grupo, creador: Bool) async {
        trabajando = true
        defer { trabajando = false }
        let prueba = Firestore(grupo: g)
        do {
            _ = try await prueba.tomas(desde: Fechas.hoy)
        } catch {
            avisoError = error.localizedDescription
            return
        }
        let defaults = UserDefaults.standard
        defaults.set(nombre.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "nombre")
        defaults.set(g.codigo, forKey: "grupo")
        defaults.set(creador, forKey: "esCreador")
        defaults.removeObject(forKey: "tomasConocidas")
        defaults.removeObject(forKey: "primeraSyncHecha")
        grupo = g
        api = prueba
        codigoRecibido = nil
        estado = .listo
        await refrescar(completo: true)
    }

    func reiniciar() {
        UserDefaults.standard.removeObject(forKey: "grupo")
        grupo = nil
        api = nil
        tomas = [:]
        ultimaSync = nil
        estado = .sinConfigurar
    }

    func abrir(_ url: URL) {
        guard url.scheme == "rayco", let g = Grupo(codigo: url.absoluteString) else { return }
        if estado == .listo {
            if g != grupo {
                avisoError = "Este iPhone ya está unido a un registro. Para cambiarlo: Ajustes de la app, \"Cambiar de registro\"."
            }
        } else {
            codigoRecibido = g.codigo
        }
    }

    // MARK: Lectura

    func toma(fecha: String, turno: Turno, medicamento: Medicamento) -> Toma? {
        tomas[Toma.clave(fecha: fecha, turno: turno, medicamento: medicamento)]
    }

    /// `completo`: últimos 14 días. Si no, solo hoy (más barato para el refresco periódico).
    func refrescar(completo: Bool = false) async {
        guard estado == .listo, let api, !refrescando else { return }
        refrescando = true
        defer { refrescando = false }

        let desde = completo ? (Fechas.ultimosDias(diasHistorial).last ?? Fechas.hoy) : Fechas.hoy
        do {
            let recibidas = try await api.tomas(desde: desde)
            var nuevas = tomas.filter { $0.value.fecha < desde }
            for t in recibidas { nuevas[t.id] = t }
            avisarDeTomasAjenas(nuevas)
            tomas = nuevas
            ultimaSync = Date()
            Avisos.reprogramar(tomas: nuevas)
        } catch {
            if ultimaSync == nil || completo { avisoError = error.localizedDescription }
        }
    }

    /// Aviso local cuando aparecen tomas nuevas marcadas por la otra persona.
    private func avisarDeTomasAjenas(_ nuevas: [String: Toma]) {
        let defaults = UserDefaults.standard
        let conocidas = Set(defaults.stringArray(forKey: "tomasConocidas") ?? [])
        let primeraVez = !defaults.bool(forKey: "primeraSyncHecha")
        defaults.set(Array(nuevas.keys), forKey: "tomasConocidas")
        defaults.set(true, forKey: "primeraSyncHecha")
        guard !primeraVez else { return }

        let limite = Date().addingTimeInterval(-6 * 3600)
        let ajenas = nuevas.values.filter {
            !conocidas.contains($0.id) && $0.dadoPor != nombre && $0.hora > limite
        }
        if !ajenas.isEmpty { Avisos.notificarTomasAjenas(ajenas) }
    }

    // MARK: Escritura

    func marcar(_ medicamentos: [Medicamento], turno: Turno, fecha: String) async {
        guard let api else { return }
        let pendientes = medicamentos.filter { toma(fecha: fecha, turno: turno, medicamento: $0) == nil }
        guard !pendientes.isEmpty else { return }

        let previas = tomas
        let ahora = Date()
        let nuevas = pendientes.map {
            Toma(fecha: fecha, turno: turno, medicamento: $0, dadoPor: nombre, hora: ahora)
        }
        for t in nuevas { tomas[t.id] = t }
        marcarComoConocidas(nuevas.map(\.id))

        trabajando = true
        defer { trabajando = false }
        do {
            try await api.guardar(nuevas)
            Avisos.reprogramar(tomas: tomas)
        } catch {
            tomas = previas
            avisoError = "No se ha podido guardar: \(error.localizedDescription)"
        }
    }

    func desmarcar(_ medicamento: Medicamento, turno: Turno, fecha: String) async {
        guard let api else { return }
        let clave = Toma.clave(fecha: fecha, turno: turno, medicamento: medicamento)
        let previas = tomas
        tomas[clave] = nil

        trabajando = true
        defer { trabajando = false }
        do {
            try await api.borrar(claves: [clave])
            Avisos.reprogramar(tomas: tomas)
        } catch {
            tomas = previas
            avisoError = "No se ha podido desmarcar: \(error.localizedDescription)"
        }
    }

    private func marcarComoConocidas(_ claves: [String]) {
        let defaults = UserDefaults.standard
        var conocidas = Set(defaults.stringArray(forKey: "tomasConocidas") ?? [])
        conocidas.formUnion(claves)
        defaults.set(Array(conocidas), forKey: "tomasConocidas")
    }

    // MARK: Invitación

    var mensajeInvitacion: String {
        guard let grupo else { return "" }
        return """
        Registro de pastillas de Rayco.
        Abre la app Rayco, elige "Me ha invitado mi pareja" y pega este código:

        \(grupo.codigo)

        (o toca este enlace con la app instalada: \(grupo.enlace))
        """
    }
}
