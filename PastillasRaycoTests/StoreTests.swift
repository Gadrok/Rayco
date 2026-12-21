import Foundation
@testable import PastillasRayco
import Testing

@MainActor
@Suite("Sincronización entre los dos iPhone")
struct StoreTests {
    /// A las 07:00 todavía no ha sonado ningún recordatorio del día.
    let ahora = momento("2026-12-21 07:00")
    var hoy: String { Fechas.hoy(ahora) }

    @Test("Sin conexión, lo marcado se guarda en el iPhone y se envía al volver la red")
    func sinConexionYReintento() async {
        let m = montar(ahora: ahora)
        await m.servicio.cortarConexion(true)
        m.store.marcar([.vetmedin], turno: .manana, fecha: hoy)
        await m.store.esperarSincronizacion()

        #expect(m.store.toma(fecha: hoy, turno: .manana, medicamento: .vetmedin)?.dadoPor == "Fernando")
        #expect(m.store.cambiosPorEnviar == 1)
        #expect(m.store.conexion == .sinConexion)
        #expect(await m.servicio.datos.isEmpty)

        await m.servicio.cortarConexion(false)
        await m.store.sincronizar()
        await m.store.esperarSincronizacion()
        #expect(m.store.cambiosPorEnviar == 0)
        #expect(m.store.conexion == .alDia)
        #expect(await m.servicio.datos[Toma.clave(fecha: hoy, turno: .manana, medicamento: .vetmedin)]?.dadoPor == "Fernando")
    }

    @Test("Una sincronización en curso no borra lo que se acaba de marcar")
    func lecturaEnCurso() async throws {
        let m = montar(ahora: ahora)
        await m.servicio.retenerSiguienteLectura()
        let sync = Task { await m.store.sincronizar(completo: true) }
        while !(await m.servicio.lecturaRetenida) { try await Task.sleep(for: .milliseconds(5)) }

        m.store.marcar(Turno.manana.medicamentos, turno: .manana, fecha: hoy)
        #expect(m.store.estadoTurno(.manana, fecha: hoy, ahora: ahora).completo)

        await m.servicio.soltarLectura()
        await sync.value
        await m.store.esperarSincronizacion()
        #expect(m.store.estadoTurno(.manana, fecha: hoy, ahora: ahora).completo)
        #expect(m.store.cambiosPorEnviar == 0)
        #expect(await m.servicio.datos.count == 4)
        // Y el turno completo ya no tiene recordatorios.
        #expect(!m.centro.recordatorios.contains { $0.contains("\(hoy)_manana") })
    }

    @Test("Si los dos marcan a la vez, no se pisa la toma de la otra persona")
    func conflictoAlMarcar() async {
        let deMaite = toma(hoy, .manana, .vetmedin, por: "Maite", hora: momento("2026-12-21 06:55"))
        let m = montar(ServicioFalso([deMaite]), ahora: ahora)
        // Este iPhone aún no ha visto la toma de Maite y pulsa "He dado todas".
        m.store.marcar(Turno.manana.medicamentos, turno: .manana, fecha: hoy)
        await m.store.esperarSincronizacion()

        let servidor = await m.servicio.datos
        #expect(servidor[deMaite.id]?.dadoPor == "Maite")
        #expect(servidor[deMaite.id]?.hora == deMaite.hora)
        #expect(servidor.count == 4)
        #expect(m.store.toma(fecha: hoy, turno: .manana, medicamento: .vetmedin)?.dadoPor == "Maite")
        #expect(m.store.toma(fecha: hoy, turno: .manana, medicamento: .libeo)?.dadoPor == "Fernando")
        #expect(m.store.cambiosPorEnviar == 0)
    }

    @Test("Desmarcar sin conexión no borra una toma que la pareja ha vuelto a registrar")
    func conflictoAlDesmarcar() async {
        let original = toma(hoy, .manana, .cardalis, por: "Maite", actualizada: "v1")
        let m = montar(ServicioFalso([original]), ahora: ahora)
        await m.store.sincronizar(completo: true)

        await m.servicio.cortarConexion(true)
        m.store.desmarcar(.cardalis, turno: .manana, fecha: hoy)
        await m.store.esperarSincronizacion()
        #expect(m.store.toma(fecha: hoy, turno: .manana, medicamento: .cardalis) == nil)

        // Mientras tanto, Maite la desmarca y la vuelve a marcar desde su iPhone.
        let nueva = toma(hoy, .manana, .cardalis, por: "Maite", hora: momento("2026-12-21 07:30"), actualizada: "v2")
        await m.servicio.poner(nueva)
        await m.servicio.cortarConexion(false)
        await m.store.sincronizar()
        await m.store.esperarSincronizacion()

        #expect(await m.servicio.datos[nueva.id] == nueva)
        #expect(m.store.toma(fecha: hoy, turno: .manana, medicamento: .cardalis)?.actualizada == "v2")
        #expect(m.store.cambiosPorEnviar == 0)
    }

    @Test("Desmarcar con conexión borra la toma en el servidor")
    func desmarcar() async {
        let m = montar(ServicioFalso([toma(hoy, .noche, .libeo, actualizada: "v1")]), ahora: ahora)
        await m.store.sincronizar(completo: true)
        m.store.desmarcar(.libeo, turno: .noche, fecha: hoy)
        await m.store.esperarSincronizacion()
        #expect(await m.servicio.datos.isEmpty)
        #expect(m.store.tomas.isEmpty)
    }

    @Test("Aviso de tomas nuevas de la pareja, una sola vez y aunque tengan el mismo nombre")
    func avisoDeLaPareja() async {
        let m = montar(ServicioFalso([toma(hoy, .manana, .libeo, hora: momento("2026-12-21 06:50"))]), ahora: ahora)
        await m.store.sincronizar(completo: true)
        await m.store.esperarSincronizacion()
        #expect(m.centro.inmediatos.isEmpty, "La primera sincronización no avisa de lo que ya había")

        // Se registra con el mismo nombre que este iPhone: también debe avisar.
        await m.servicio.poner(toma(hoy, .manana, .vetmedin, por: "Fernando", hora: momento("2026-12-21 06:58")))
        await m.store.sincronizar()
        await m.store.esperarSincronizacion()
        #expect(m.centro.inmediatos.count == 1)
        #expect(m.centro.inmediatos.first?.titulo == "Fernando ha dado pastillas de mañana")

        await m.store.sincronizar(completo: true)
        await m.store.esperarSincronizacion()
        #expect(m.centro.inmediatos.count == 1, "No se repite")

        m.store.marcar([.cardalis], turno: .manana, fecha: hoy)
        await m.store.esperarSincronizacion()
        #expect(m.centro.inmediatos.count == 1, "Las tomas propias no avisan")
    }

    @Test("No avisa de tomas de hace muchas horas")
    func avisoAntiguo() async {
        let m = montar(ServicioFalso(), ahora: momento("2026-12-21 22:00"))
        await m.store.sincronizar(completo: true)
        await m.servicio.poner(toma(Fechas.hoy(m.reloj.ahora), .manana, .vetmedin, hora: momento("2026-12-21 08:30")))
        await m.store.sincronizar()
        await m.store.esperarSincronizacion()
        #expect(m.centro.inmediatos.isEmpty)
    }

    @Test("Los recordatorios se anulan al completar el turno y al desvincular el iPhone")
    func recordatorios() async {
        let m = montar(ahora: ahora)
        await m.store.sincronizar(completo: true)
        await m.store.esperarSincronizacion()
        #expect(m.centro.recordatorios.contains("recordatorio_\(hoy)_manana_1"))
        #expect(m.centro.recordatorios.count == PlanAvisos.dias * 6)

        m.store.marcar(Turno.manana.medicamentos, turno: .manana, fecha: hoy)
        await m.store.esperarSincronizacion()
        #expect(!m.centro.recordatorios.contains("recordatorio_\(hoy)_manana_1"))
        #expect(!m.centro.recordatorios.contains("recordatorio_\(hoy)_manana_2"))

        await m.store.reiniciar()
        #expect(m.centro.recordatorios.isEmpty)
        #expect(m.store.estado == .sinConfigurar)
        #expect(m.defaults.data(forKey: Claves.registro) == nil)
    }

    @Test("Las tomas se ven al abrir la app aunque no haya conexión")
    func copiaLocal() async {
        let m = montar(ServicioFalso([toma(hoy, .manana, .vetmedin)]), ahora: ahora)
        await m.store.sincronizar(completo: true)
        #expect(m.store.tomas.count == 1)

        let otra = ServicioFalso()
        await otra.cortarConexion(true)
        let reabierta = montar(otra, ahora: ahora, defaults: m.defaults)
        #expect(reabierta.store.estado == .listo)
        #expect(reabierta.store.tomas.count == 1)
        #expect(reabierta.store.ultimaSync != nil)
    }

    @Test("Al corregir un día anterior se guarda la hora prevista del turno")
    func correccionDiaAnterior() async {
        let m = montar(ahora: ahora)
        let ayer = Fechas.dia(hoy, mas: -1)!
        m.store.marcar([.libeo], turno: .noche, fecha: ayer)
        let t = m.store.toma(fecha: ayer, turno: .noche, medicamento: .libeo)
        #expect(t?.hora == Fechas.fechaHora(dia: ayer, minutos: Turno.noche.minutosPorDefecto))
        let deHoy = { () -> Date? in
            m.store.marcar([.vetmedin], turno: .manana, fecha: hoy)
            return m.store.toma(fecha: hoy, turno: .manana, medicamento: .vetmedin)?.hora
        }()
        #expect(deHoy == ahora)
        await m.store.esperarSincronizacion()
    }

    @Test("El nombre no puede quedar vacío y sin nombre el iPhone sigue vinculado")
    func nombre() {
        let m = montar(ahora: ahora)
        #expect(!m.store.cambiarNombre("   "))
        #expect(m.store.nombre == "Fernando")
        #expect(m.store.cambiarNombre(" Fer "))
        #expect(m.defaults.string(forKey: Claves.nombre) == "Fer")

        let sinNombre = montar(ahora: ahora, nombre: "")
        #expect(sinNombre.store.estado == .listo)
        #expect(sinNombre.store.nombreParaTomas == "Sin nombre")
    }

    @Test("Unirse con un código no válido no cambia nada")
    func codigoNoValido() async {
        let m = montar(ahora: ahora, configurado: false)
        await m.store.unirse(nombre: "Maite", codigo: "esto no es un código")
        #expect(m.store.estado == .sinConfigurar)
        #expect(m.store.avisoError != nil)
    }

    @Test("Unirse a un registro lee sus tomas y no avisa de las que ya había")
    func unirse() async {
        let m = montar(ServicioFalso([toma(hoy, .manana, .vetmedin, hora: momento("2026-12-21 06:59"))]),
                       ahora: ahora, configurado: false)
        await m.store.unirse(nombre: "Maite", codigo: Demo.grupo.enlace)
        await m.store.esperarSincronizacion()
        #expect(m.store.estado == .listo)
        #expect(m.store.nombre == "Maite")
        #expect(m.store.tomas.count == 1)
        #expect(m.centro.inmediatos.isEmpty)
        m.store.pararSondeo()
    }
}
