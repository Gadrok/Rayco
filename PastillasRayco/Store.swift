import Network
import SwiftUI
import UIKit
import UserNotifications

@MainActor
final class Store: ObservableObject {
    static let shared = Store(entorno: Entorno.actual)

    enum Estado: Equatable {
        case sinConfigurar
        case listo
    }

    /// Cómo está la sincronización, para mostrarlo en pantalla.
    enum Conexion: Equatable {
        case alDia
        case sinConexion
        case error(String)
    }

    @Published private(set) var estado: Estado = .sinConfigurar
    @Published private(set) var grupo: Grupo?
    @Published private(set) var registro = Registro() {
        didSet { tomas = registro.visibles }
    }
    /// Tomas que se muestran: el servidor más los cambios propios pendientes de enviar.
    @Published private(set) var tomas: [String: Toma] = [:]
    @Published private(set) var ultimaSync: Date?
    @Published private(set) var conexion: Conexion = .alDia
    @Published private(set) var sincronizando = false
    /// Se está creando o uniendo a un registro.
    @Published private(set) var trabajando = false
    @Published private(set) var nombre: String
    @Published private(set) var permisoAvisos: UNAuthorizationStatus = .notDetermined
    @Published var avisoError: String?
    /// Código recibido por enlace rayco:// antes de configurar la app.
    @Published var codigoRecibido: String?

    let defaults: UserDefaults
    let avisos: ProgramadorAvisos
    let diasHistorial = 14
    private let crearServicio: (Grupo) -> ServicioTomas
    private let reloj: () -> Date
    private let esDemo: Bool
    private var servicio: ServicioTomas?

    /// Cambia al crear o abandonar un registro, para ignorar respuestas de peticiones anteriores.
    private var epoca = 0
    private var tareaSync: Task<Void, Never>?
    private var otraVuelta = false
    private var pedirCompleto = false
    private var enviando: UUID?
    private var sondeo: Task<Void, Never>?
    private var monitorRed: NWPathMonitor?
    private var observadores: [NSObjectProtocol] = []

    init(entorno: Entorno) {
        defaults = entorno.defaults
        crearServicio = entorno.crearServicio
        reloj = entorno.reloj
        esDemo = entorno.esDemo
        avisos = ProgramadorAvisos(centro: entorno.centro, ajustes: Ajustes(defaults: entorno.defaults), reloj: entorno.reloj)
        nombre = entorno.defaults.string(forKey: Claves.nombre) ?? ""

        if let g = Grupo.guardado(en: defaults) {
            grupo = g
            servicio = crearServicio(g)
            estado = .listo
            registro = cargarRegistro()
            ultimaSync = defaults.object(forKey: Claves.ultimaSync) as? Date
        }
        tomas = registro.visibles
        if entorno.vigilarSistema { vigilarSistema() }
    }

    // MARK: Identidad local

    var esCreador: Bool { defaults.bool(forKey: Claves.esCreador) }

    /// Nombre con el que se guardan las tomas (nunca vacío).
    var nombreParaTomas: String {
        let n = nombre.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? "Sin nombre" : n
    }

    /// Guarda el nombre si no está vacío. Devuelve si se ha guardado.
    @discardableResult
    func cambiarNombre(_ nuevo: String) -> Bool {
        let limpio = nuevo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpio.isEmpty else { return false }
        if limpio != nombre {
            nombre = limpio
            defaults.set(limpio, forKey: Claves.nombre)
        }
        return true
    }

    var cambiosPorEnviar: Int { registro.pendientes.count }

    func pendienteDeEnvio(_ clave: String) -> Bool { registro.pendiente(clave) }

    /// Hay tomas registradas por otra persona.
    var parejaActiva: Bool {
        tomas.values.contains { $0.dadoPor != nombre }
    }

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

    private func activar(nombre nuevoNombre: String, grupo g: Grupo, creador: Bool) async {
        guard !nuevoNombre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            avisoError = "Escribe tu nombre."
            return
        }
        trabajando = true
        defer { trabajando = false }
        let prueba = crearServicio(g)
        do {
            _ = try await prueba.tomas(desde: Fechas.hoy(reloj()))
        } catch {
            avisoError = error.localizedDescription
            return
        }
        cambiarNombre(nuevoNombre)
        defaults.set(g.codigo, forKey: Claves.grupo)
        defaults.set(creador, forKey: Claves.esCreador)
        olvidarDatosLocales()
        epoca += 1
        grupo = g
        servicio = prueba
        codigoRecibido = nil
        estado = .listo
        await pedirPermisoAvisos()
        await sincronizar(completo: true)
        empezarSondeo()
    }

    /// Desvincula este iPhone. No borra ninguna toma del servidor.
    func reiniciar() async {
        epoca += 1
        pararSondeo()
        defaults.removeObject(forKey: Claves.grupo)
        olvidarDatosLocales()
        grupo = nil
        servicio = nil
        estado = .sinConfigurar
        await avisos.anularTodo()
    }

    private func olvidarDatosLocales() {
        for clave in [Claves.registro, Claves.ultimaSync, Claves.huellasConocidas,
                      Claves.tomasConocidasAntiguas, Claves.primeraSyncHecha] {
            defaults.removeObject(forKey: clave)
        }
        registro = Registro()
        ultimaSync = nil
        conexion = .alDia
    }

    func abrir(_ url: URL) {
        guard url.scheme == "rayco", let g = Grupo(codigo: url.absoluteString) else { return }
        if estado == .listo {
            if g != grupo {
                avisoError = "Este iPhone ya está unido a un registro. Para cambiarlo: pestaña Ajustes, \"Cambiar de registro\"."
            }
        } else {
            codigoRecibido = g.codigo
        }
    }

    // MARK: Lectura

    func toma(fecha: String, turno: Turno, medicamento: Medicamento) -> Toma? {
        tomas[Toma.clave(fecha: fecha, turno: turno, medicamento: medicamento)]
    }

    func estadoTurno(_ turno: Turno, fecha: String, ahora: Date) -> EstadoTurno {
        EstadoTurno(turno: turno, fecha: fecha, tomas: tomas, ahora: ahora,
                    minutosPrevistos: Ajustes(defaults: defaults).minutos(turno))
    }

    /// Envía los cambios pendientes y lee las tomas del servidor.
    /// Nunca hay dos sincronizaciones a la vez: si se pide otra mientras una está en marcha,
    /// se hace una vuelta más al terminar y esta llamada espera a que acabe.
    /// `completo`: últimos 14 días; si no, solo hoy (más barato para el sondeo periódico).
    /// `manual`: la ha pedido la persona (deslizar hacia abajo), así que los errores se muestran.
    func sincronizar(completo: Bool = false, manual: Bool = false) async {
        guard estado == .listo else { return }
        if completo { pedirCompleto = true }
        if let tarea = tareaSync {
            otraVuelta = true
            await tarea.value
        } else {
            let tarea = Task { await bucleSync() }
            tareaSync = tarea
            await tarea.value
        }
        if manual, case .error(let texto) = conexion { avisoError = texto }
        if manual, conexion == .sinConexion { avisoError = "Sin conexión a internet. Lo que marques se guarda en este iPhone y se enviará solo al recuperar la conexión." }
    }

    /// Espera a que no quede ninguna sincronización en marcha (lo usan las pruebas).
    func esperarSincronizacion() async {
        for _ in 0..<20 {
            await Task.yield()
            if let t = tareaSync { await t.value }
        }
        await avisos.esperar()
    }

    private func bucleSync() async {
        sincronizando = true
        repeat {
            otraVuelta = false
            let envioCorrecto = await enviarPendientes()
            let completo = pedirCompleto
            pedirCompleto = false
            await leer(completo: completo, envioCorrecto: envioCorrecto)
        } while otraVuelta && estado == .listo
        sincronizando = false
        tareaSync = nil
    }

    private func leer(completo: Bool, envioCorrecto: Bool) async {
        guard let servicio, !Task.isCancelled else { return }
        let epocaInicial = epoca
        let ahora = reloj()
        let hoy = Fechas.hoy(ahora)
        let desde = completo ? (Fechas.ultimosDias(diasHistorial, desde: ahora).last ?? hoy) : hoy
        do {
            let recibidas = try await servicio.tomas(desde: desde)
            guard epocaInicial == epoca else { return }
            registro.aplicarLectura(recibidas, desde: desde)
            if let limite = Fechas.dia(hoy, mas: -(diasHistorial + 1)) {
                registro.podar(antesDe: limite)
            }
            ultimaSync = reloj()
            if envioCorrecto { conexion = .alDia }
            guardarRegistro()
            await avisarDeTomasAjenas(recibidas)
            avisos.reprogramar(tomas: tomas)
        } catch {
            guard epocaInicial == epoca else { return }
            anotar(error)
        }
    }

    /// Devuelve false si algún cambio no se ha podido enviar (se reintentará en la siguiente sincronización).
    private func enviarPendientes() async -> Bool {
        guard let servicio else { return true }
        let epocaInicial = epoca
        var huboConflicto = false
        var correcto = true
        bucle: while let op = registro.pendientes.first, !Task.isCancelled {
            enviando = op.id
            do {
                let resultado: ResultadoEscritura
                switch op.tipo {
                case .poner(let t):
                    resultado = try await servicio.crear(t)
                case let .quitar(clave, actualizada):
                    resultado = try await servicio.borrar(clave: clave,
                                                          actualizada: actualizada ?? registro.remotas[clave]?.actualizada)
                }
                enviando = nil
                guard epocaInicial == epoca else { return false }
                registro.confirmar(op, resultado: resultado)
                if resultado == .conflicto { huboConflicto = true }
                guardarRegistro()
            } catch {
                enviando = nil
                guard epocaInicial == epoca else { return false }
                if let e = error as? ErrorSync, e.esDefinitivo {
                    registro.descartar(op)
                    guardarRegistro()
                    avisoError = "Firebase ha rechazado un cambio y no se ha guardado: \(e.localizedDescription)"
                    continue bucle
                }
                anotar(error)
                correcto = false
                break bucle
            }
        }
        // Si alguien se adelantó, se relee todo para mostrar lo que hay de verdad.
        if huboConflicto { pedirCompleto = true }
        return correcto
    }

    private func anotar(_ error: Error) {
        if (error as? ErrorSync) == .sinConexion || error is CancellationError {
            conexion = .sinConexion
        } else {
            conexion = .error(error.localizedDescription)
        }
    }

    // MARK: Aviso de tomas de la pareja

    /// Avisa de las tomas que aparecen por primera vez y no ha marcado este iPhone.
    /// Se reconoce cada toma por su clave y su hora, no por el nombre (funciona aunque los dos usen el mismo).
    private func avisarDeTomasAjenas(_ recibidas: [Toma]) async {
        let guardadas = defaults.stringArray(forKey: Claves.huellasConocidas)
        var conocidas = Set(guardadas ?? [])
        let primeraVez = guardadas == nil
        let nuevas = recibidas.filter { !conocidas.contains($0.huella) }
        conocidas.formUnion(recibidas.map(\.huella))
        guardarHuellas(conocidas)
        guard !primeraVez, !esDemo else { return }

        let limite = reloj().addingTimeInterval(-PlanAvisos.antiguedadMaxima)
        let ajenas = nuevas.filter { ($0.hora ?? .distantPast) > limite }
        if !ajenas.isEmpty { await avisos.notificarAjenas(ajenas) }
    }

    private func anotarComoPropias(_ tomas: [Toma]) {
        var conocidas = Set(defaults.stringArray(forKey: Claves.huellasConocidas) ?? [])
        conocidas.formUnion(tomas.map(\.huella))
        guardarHuellas(conocidas)
    }

    private func guardarHuellas(_ huellas: Set<String>) {
        // Solo se conservan las de los últimos días (la clave empieza por la fecha).
        let limite = Fechas.dia(Fechas.hoy(reloj()), mas: -(diasHistorial + 2)) ?? ""
        defaults.set(huellas.filter { $0 >= limite }.sorted(), forKey: Claves.huellasConocidas)
    }

    // MARK: Escritura

    func marcar(_ medicamentos: [Medicamento], turno: Turno, fecha: String) {
        guard estado == .listo else { return }
        let ahora = Fechas.alSegundo(reloj())
        // Al corregir un día anterior se guarda la hora prevista del turno, no la del momento de corregir.
        let hora: Date
        if fecha < Fechas.hoy(ahora),
           let prevista = Fechas.fechaHora(dia: fecha, minutos: Ajustes(defaults: defaults).minutos(turno)) {
            hora = prevista
        } else {
            hora = ahora
        }
        let candidatas = medicamentos.map {
            Toma(fecha: fecha, turno: turno, medicamento: $0, dadoPor: nombreParaTomas, hora: hora)
        }
        let nuevas = registro.poner(candidatas, enviando: enviando)
        guard !nuevas.isEmpty else { return }
        anotarComoPropias(nuevas)
        guardarRegistro()
        avisos.reprogramar(tomas: tomas)
        Task { await sincronizar() }
    }

    func desmarcar(_ medicamento: Medicamento, turno: Turno, fecha: String) {
        guard estado == .listo else { return }
        let clave = Toma.clave(fecha: fecha, turno: turno, medicamento: medicamento)
        guard registro.quitar(clave, enviando: enviando) else { return }
        guardarRegistro()
        avisos.reprogramar(tomas: tomas)
        Task { await sincronizar() }
    }

    // MARK: Persistencia local

    private func cargarRegistro() -> Registro {
        guard let datos = defaults.data(forKey: Claves.registro),
              let r = try? JSONDecoder().decode(Registro.self, from: datos) else { return Registro() }
        return r
    }

    private func guardarRegistro() {
        if let datos = try? JSONEncoder().encode(registro) {
            defaults.set(datos, forKey: Claves.registro)
        }
        if let ultimaSync { defaults.set(ultimaSync, forKey: Claves.ultimaSync) }
    }

    // MARK: Ciclo de vida

    func cambioDeFase(_ fase: ScenePhase) {
        switch fase {
        case .active:
            Task {
                await comprobarPermisoAvisos()
                await sincronizar(completo: true)
            }
            empezarSondeo()
        case .background:
            pararSondeo()
            if !esDemo { Fondo.programar() }
        default:
            break
        }
    }

    /// Con la app abierta: cada 30 segundos se consulta hoy, y cada 5 minutos los 14 días
    /// (así también llegan las correcciones de días anteriores).
    func empezarSondeo() {
        guard sondeo == nil, estado == .listo, !esDemo else { return }
        sondeo = Task { [weak self] in
            var vuelta = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled, let self else { return }
                vuelta += 1
                await self.sincronizar(completo: vuelta % 10 == 0)
            }
        }
    }

    func pararSondeo() {
        sondeo?.cancel()
        sondeo = nil
    }

    func actualizarAvisos() {
        avisos.reprogramar(tomas: tomas)
    }

    func comprobarPermisoAvisos() async {
        permisoAvisos = await avisos.centro.permiso()
        if permisoAvisos == .notDetermined, estado == .listo {
            await pedirPermisoAvisos()
        }
    }

    private func pedirPermisoAvisos() async {
        await avisos.centro.pedirPermiso()
        permisoAvisos = await avisos.centro.permiso()
        avisos.reprogramar(tomas: tomas)
    }

    /// Cambio de día, de hora del sistema o de zona horaria, y recuperación de la conexión.
    private func vigilarSistema() {
        let centro = NotificationCenter.default
        let nombres: [Notification.Name] = [.NSCalendarDayChanged, UIApplication.significantTimeChangeNotification,
                                            .NSSystemTimeZoneDidChange]
        for n in nombres {
            observadores.append(centro.addObserver(forName: n, object: nil, queue: .main) { [weak self] aviso in
                if aviso.name == .NSSystemTimeZoneDidChange { NSTimeZone.resetSystemTimeZone() }
                Task { @MainActor in
                    guard let self else { return }
                    self.objectWillChange.send()
                    self.avisos.reprogramar(tomas: self.tomas)
                    await self.sincronizar(completo: true)
                }
            })
        }

        let monitor = NWPathMonitor()
        let estadoRed = EstadoRed()
        monitor.pathUpdateHandler = { [weak self] ruta in
            guard estadoRed.cambiar(conectado: ruta.status == .satisfied) else { return }
            Task { @MainActor in await self?.sincronizar() }
        }
        monitor.start(queue: DispatchQueue(label: "es.fjhr.rayco.red"))
        monitorRed = monitor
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

/// Recuerda si había conexión, para sincronizar solo cuando se recupera.
private final class EstadoRed: @unchecked Sendable {
    private let cerrojo = NSLock()
    private var conectado = true

    /// Devuelve true si la conexión acaba de volver.
    func cambiar(conectado ahora: Bool) -> Bool {
        cerrojo.lock()
        defer { cerrojo.unlock() }
        let recuperada = ahora && !conectado
        conectado = ahora
        return recuperada
    }
}
