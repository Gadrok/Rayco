import Foundation
@testable import PastillasRayco
import Testing

@Suite("Fechas y turnos")
struct FechasTests {
    let cal = calendarioMadrid()

    @Test("La clave del día usa la hora local, también cerca de medianoche")
    func claveCercaDeMedianoche() {
        // 23:30 UTC del 21 es ya las 00:30 del 22 en Madrid.
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let instante = utc.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 23, minute: 30))!
        #expect(Fechas.clave(de: instante, calendario: cal) == "2026-12-22")
        #expect(Fechas.clave(de: instante, calendario: utc) == "2026-12-21")
    }

    @Test("Últimos días consecutivos aunque haya cambio de hora")
    func ultimosDiasConCambioDeHora() {
        let dias = Fechas.ultimosDias(4, desde: momento("2026-03-30 00:15", cal), calendario: cal)
        #expect(dias == ["2026-03-30", "2026-03-29", "2026-03-28", "2026-03-27"])
        let otono = Fechas.ultimosDias(3, desde: momento("2026-10-26 23:50", cal), calendario: cal)
        #expect(otono == ["2026-10-26", "2026-10-25", "2026-10-24"])
    }

    @Test("Hora de un turno el día del cambio al horario de verano")
    func horaDeTurnoEnCambioDeHora() {
        // El 29 de marzo de 2026 a las 2:00 pasan a ser las 3:00 en España.
        let f = Fechas.fechaHora(dia: "2026-03-29", minutos: 8 * 60 + 30, calendario: cal)!
        let c = cal.dateComponents([.day, .hour, .minute], from: f)
        #expect(c.day == 29 && c.hour == 8 && c.minute == 30)
        let otono = Fechas.fechaHora(dia: "2026-10-25", minutos: 21 * 60 + 30, calendario: cal)!
        #expect(cal.dateComponents([.hour, .minute], from: otono) == DateComponents(hour: 21, minute: 30))
    }

    @Test("Un aviso que pasa de medianoche cae al día siguiente")
    func avisoPasadaMedianoche() {
        let f = Fechas.fechaHora(dia: "2026-12-31", minutos: 24 * 60 + 30, calendario: cal)!
        #expect(Fechas.clave(de: f, calendario: cal) == "2027-01-01")
        #expect(Fechas.hora(f, calendario: cal) == "00:30")
    }

    @Test("Día legible: hoy, ayer y fecha con solo la primera mayúscula")
    func diaLegible() {
        let ahora = momento("2026-12-23 10:00", cal)
        #expect(Fechas.diaLegible("2026-12-23", ahora: ahora, calendario: cal) == "Hoy")
        #expect(Fechas.diaLegible("2026-12-22", ahora: ahora, calendario: cal) == "Ayer")
        #expect(Fechas.diaLegible("2026-12-21", ahora: ahora, calendario: cal) == "Lunes 21 de diciembre")
    }

    @Test("Fechas de Firestore con nanosegundos")
    func fechasISO() {
        let f = Fechas.desdeISO("2026-12-21T08:34:12.123456789Z")
        #expect(f != nil)
        #expect(Fechas.aISO(f!) == "2026-12-21T08:34:12Z")
        #expect(Fechas.desdeISO("no es una fecha") == nil)
    }

    @Test("Texto de minutos")
    func textoMinutos() {
        #expect(Fechas.textoMinutos(8 * 60 + 5) == "08:05")
        #expect(Fechas.textoMinutos(24 * 60 + 30) == "00:30")
    }
}

@Suite("Modelo")
struct ModeloTests {
    let cal = calendarioMadrid()

    @Test("La pauta no ha cambiado")
    func pauta() {
        #expect(Turno.manana.medicamentos == [.vetmedin, .terbasmin, .cardalis, .libeo])
        #expect(Turno.mediodia.medicamentos == [.vetmedin, .terbasmin])
        #expect(Turno.noche.medicamentos == [.vetmedin, .terbasmin, .libeo])
    }

    @Test("Clave del documento compatible con la versión anterior")
    func claveDocumento() {
        #expect(Toma.clave(fecha: "2026-12-21", turno: .manana, medicamento: .vetmedin) == "2026-12-21_manana_vetmedin")
    }

    @Test("El código del registro se encuentra en un mensaje o en un enlace")
    func codigoDelGrupo() {
        let g = Grupo.nuevo(proyecto: "rayco-pastillas-1a2b3")
        #expect(g.secreto.count == 40)
        #expect(Grupo(codigo: g.codigo) == g)
        #expect(Grupo(codigo: "Hola, pega esto: \(g.codigo) gracias") == g)
        #expect(Grupo(codigo: g.enlace) == g)
        #expect(Grupo(codigo: "rayco-pastillas:corto") == nil)
        #expect(Grupo.esProyectoValido("rayco-pastillas-1a2b3"))
        #expect(!Grupo.esProyectoValido("Rayco Pastillas"))
    }

    @Test("La huella cambia si la toma se vuelve a registrar")
    func huella() {
        let a = toma("2026-12-21", .manana, .vetmedin, hora: momento("2026-12-21 08:30", cal))
        let b = toma("2026-12-21", .manana, .vetmedin, hora: momento("2026-12-21 09:10", cal))
        #expect(a.huella != b.huella)
        #expect(a.huella == toma("2026-12-21", .manana, .vetmedin, por: "Otro", hora: a.hora).huella)
    }

    @Test("Estado de un turno: pendiente, atrasado, a medias y completo")
    func estadoTurno() {
        let fecha = "2026-12-21"
        let minutos = 8 * 60 + 30
        var tomas: [String: Toma] = [:]
        let pronto = EstadoTurno(turno: .manana, fecha: fecha, tomas: tomas, ahora: momento("2026-12-21 08:50", cal),
                                 minutosPrevistos: minutos, calendario: cal)
        #expect(!pronto.atrasado && !pronto.completo)
        #expect(pronto.texto == "Prevista a las 08:30")

        let tarde = EstadoTurno(turno: .manana, fecha: fecha, tomas: tomas, ahora: momento("2026-12-21 09:01", cal),
                                minutosPrevistos: minutos, calendario: cal)
        #expect(tarde.atrasado)

        let t = toma(fecha, .manana, .vetmedin)
        tomas[t.id] = t
        let medias = EstadoTurno(turno: .manana, fecha: fecha, tomas: tomas, ahora: momento("2026-12-21 09:01", cal),
                                 minutosPrevistos: minutos, calendario: cal)
        #expect(medias.texto == "Faltan 3 de 4")

        for m in Turno.manana.medicamentos {
            let x = toma(fecha, .manana, m, por: m == .libeo ? "Fernando" : "Maite",
                         hora: momento("2026-12-21 08:4\(Turno.manana.medicamentos.firstIndex(of: m)!)", cal))
            tomas[x.id] = x
        }
        let completo = EstadoTurno(turno: .manana, fecha: fecha, tomas: tomas, ahora: momento("2026-12-21 12:00", cal),
                                   minutosPrevistos: minutos, calendario: cal)
        #expect(completo.completo && !completo.atrasado)
        #expect(completo.texto == "Dadas por Fernando y Maite a las 08:43")
    }

    @Test("Un día anterior sin dar cuenta como atrasado; uno futuro no")
    func estadoDiaAnterior() {
        let ahora = momento("2026-12-21 07:00", cal)
        let ayer = EstadoTurno(turno: .noche, fecha: "2026-12-20", tomas: [:], ahora: ahora,
                               minutosPrevistos: 21 * 60 + 30, calendario: cal)
        #expect(ayer.atrasado)
        let hoy = EstadoTurno(turno: .noche, fecha: "2026-12-21", tomas: [:], ahora: ahora,
                              minutosPrevistos: 21 * 60 + 30, calendario: cal)
        #expect(!hoy.atrasado)
    }
}
