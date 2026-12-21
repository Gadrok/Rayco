import Foundation
@testable import PastillasRayco
import Testing

@Suite("Fusión de tomas")
struct RegistroTests {
    let dia = "2026-12-21"

    @Test("Marcar solo añade lo que falta")
    func ponerSoloLoQueFalta() {
        var r = Registro()
        r.remotas[toma(dia, .manana, .vetmedin).id] = toma(dia, .manana, .vetmedin)
        let nuevas = r.poner(Turno.manana.medicamentos.map { toma(dia, .manana, $0, por: "Fernando") })
        #expect(nuevas.count == 3)
        #expect(r.pendientes.count == 3)
        #expect(r.visibles.count == 4)
        #expect(r.visibles[toma(dia, .manana, .vetmedin).id]?.dadoPor == "Maite")
    }

    @Test("Una lectura del servidor no borra los cambios pendientes")
    func lecturaRespetaPendientes() {
        var r = Registro()
        let propia = toma(dia, .noche, .libeo, por: "Fernando")
        r.poner([propia])
        r.aplicarLectura([toma(dia, .manana, .vetmedin)], desde: dia)
        #expect(r.visibles[propia.id] != nil)
        #expect(r.visibles.count == 2)
    }

    @Test("Una lectura parcial conserva los días anteriores")
    func lecturaParcial() {
        var r = Registro()
        let ayer = toma("2026-12-20", .noche, .libeo)
        r.aplicarLectura([ayer, toma(dia, .manana, .vetmedin)], desde: "2026-12-07")
        r.aplicarLectura([], desde: dia)
        #expect(r.remotas[ayer.id] != nil)
        #expect(r.remotas.count == 1)
        r.podar(antesDe: dia)
        #expect(r.remotas.isEmpty)
    }

    @Test("Desmarcar algo que aún no se ha enviado lo retira de la cola")
    func desmarcarSinEnviar() {
        var r = Registro()
        let t = toma(dia, .manana, .cardalis, por: "Fernando")
        r.poner([t])
        let quitada = r.quitar(t.id)
        #expect(quitada)
        #expect(r.pendientes.isEmpty)
        #expect(r.visibles[t.id] == nil)
        let otraVez = r.quitar(t.id)
        #expect(!otraVez)
    }

    @Test("Desmarcar algo que está en camino añade un borrado detrás")
    func desmarcarEnCamino() {
        var r = Registro()
        let t = toma(dia, .manana, .cardalis, por: "Fernando")
        r.poner([t])
        let enCamino = r.pendientes[0].id
        let quitada = r.quitar(t.id, enviando: enCamino)
        #expect(quitada)
        #expect(r.pendientes.count == 2)
        #expect(r.visibles[t.id] == nil)
    }

    @Test("Volver a marcar tras desmarcar sin enviar recupera la toma del servidor")
    func remarcarAnulaBorrado() {
        var r = Registro()
        let original = toma(dia, .mediodia, .vetmedin)
        r.remotas[original.id] = original
        r.quitar(original.id)
        #expect(r.pendientes.count == 1)
        r.poner([toma(dia, .mediodia, .vetmedin, por: "Fernando")])
        #expect(r.pendientes.isEmpty)
        #expect(r.visibles[original.id] == original)
    }

    @Test("El borrado recuerda la versión que se quería borrar")
    func borradoConVersion() {
        var r = Registro()
        let original = toma(dia, .mediodia, .vetmedin, actualizada: "v7")
        r.remotas[original.id] = original
        r.quitar(original.id)
        #expect(r.pendientes.first?.tipo == .quitar(clave: original.id, actualizada: "v7"))
    }

    @Test("Confirmaciones del servidor")
    func confirmar() {
        var r = Registro()
        let t = toma(dia, .noche, .vetmedin, por: "Fernando", actualizada: nil)
        r.poner([t])
        let op = r.pendientes[0]
        r.confirmar(op, resultado: .hecho(actualizada: "s1"))
        #expect(r.pendientes.isEmpty)
        #expect(r.remotas[t.id]?.actualizada == "s1")

        // Conflicto al crear: la toma sigue apareciendo como dada.
        var c = Registro()
        let u = toma(dia, .noche, .terbasmin, por: "Fernando")
        c.poner([u])
        c.confirmar(c.pendientes[0], resultado: .conflicto)
        #expect(c.pendientes.isEmpty)
        #expect(c.visibles[u.id] != nil)

        // Conflicto al borrar: se respeta lo que hay en el servidor.
        var d = Registro()
        d.remotas[u.id] = u
        d.quitar(u.id)
        d.confirmar(d.pendientes[0], resultado: .conflicto)
        #expect(d.visibles[u.id] != nil)
    }

    @Test("El registro se guarda y se recupera")
    func codificable() throws {
        var r = Registro()
        r.remotas[toma(dia, .manana, .libeo).id] = toma(dia, .manana, .libeo)
        r.poner([toma(dia, .noche, .libeo, por: "Fernando")])
        r.quitar(toma(dia, .manana, .libeo).id)
        let datos = try JSONEncoder().encode(r)
        #expect(try JSONDecoder().decode(Registro.self, from: datos) == r)
    }
}
