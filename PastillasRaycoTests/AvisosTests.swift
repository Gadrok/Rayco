import Foundation
@testable import PastillasRayco
import Testing

@Suite("Recordatorios")
struct AvisosTests {
    let cal = calendarioMadrid()

    func ajustes(recordatorios: Bool = true, segundo: Bool = true, manana: Int? = nil) -> Ajustes {
        let d = UserDefaults(suiteName: "avisos.\(UUID().uuidString)")!
        d.set(recordatorios, forKey: Claves.recordatoriosActivos)
        d.set(segundo, forKey: Claves.segundoAviso)
        if let manana { d.set(manana, forKey: Turno.manana.claveHora) }
        return Ajustes(defaults: d)
    }

    @Test("Diez días con dos avisos por turno, sin pasar del límite de iOS")
    func cantidad() {
        let plan = PlanAvisos.planificar(tomas: [:], ahora: momento("2026-12-21 06:00", cal), ajustes: ajustes(), calendario: cal)
        #expect(plan.count == PlanAvisos.dias * 3 * 2)
        #expect(plan.count <= 64)
        #expect(Set(plan.map(\.id)).count == plan.count)
        let sinSegundo = PlanAvisos.planificar(tomas: [:], ahora: momento("2026-12-21 06:00", cal),
                                               ajustes: ajustes(segundo: false), calendario: cal)
        #expect(sinSegundo.count == PlanAvisos.dias * 3)
    }

    @Test("Sin recordatorios activos no se programa nada")
    func desactivados() {
        #expect(PlanAvisos.planificar(tomas: [:], ahora: Date(), ajustes: ajustes(recordatorios: false), calendario: cal).isEmpty)
    }

    @Test("Un turno completo no tiene recordatorio y uno a medias avisa de lo que falta")
    func turnoCompleto() {
        let dia = "2026-12-21"
        var tomas: [String: Toma] = [:]
        for m in Turno.manana.medicamentos { tomas[toma(dia, .manana, m).id] = toma(dia, .manana, m) }
        tomas[toma(dia, .noche, .vetmedin).id] = toma(dia, .noche, .vetmedin)
        let plan = PlanAvisos.planificar(tomas: tomas, ahora: momento("2026-12-21 06:00", cal), ajustes: ajustes(), calendario: cal)
        #expect(!plan.contains { $0.id.hasPrefix("recordatorio_2026-12-21_manana") })
        let noche = plan.first { $0.id == "recordatorio_2026-12-21_noche_1" }
        #expect(noche?.cuerpo == "Toca darle Terbasmin y Libeo.")
        #expect(plan.first { $0.id == "recordatorio_2026-12-21_noche_2" }?.titulo == "Siguen pendientes las pastillas de noche")
    }

    @Test("No se programan horas ya pasadas")
    func horasPasadas() {
        let plan = PlanAvisos.planificar(tomas: [:], ahora: momento("2026-12-21 15:00", cal), ajustes: ajustes(), calendario: cal)
        #expect(!plan.contains { $0.id == "recordatorio_2026-12-21_manana_1" })
        #expect(!plan.contains { $0.id == "recordatorio_2026-12-21_mediodia_1" })
        #expect(plan.contains { $0.id == "recordatorio_2026-12-21_mediodia_2" })
    }

    @Test("El día del cambio de hora el aviso suena a su hora")
    func cambioDeHora() {
        let plan = PlanAvisos.planificar(tomas: [:], ahora: momento("2026-03-28 22:00", cal), ajustes: ajustes(), calendario: cal)
        let aviso = plan.first { $0.id == "recordatorio_2026-03-29_manana_1" }!
        #expect(cal.dateComponents([.hour, .minute], from: aviso.fecha) == DateComponents(hour: 8, minute: 30))
        let segundo = plan.first { $0.id == "recordatorio_2026-03-29_manana_2" }!
        #expect(cal.dateComponents([.hour, .minute], from: segundo.fecha) == DateComponents(hour: 9, minute: 30))
    }

    @Test("Se retiran los recordatorios ya mostrados de turnos completos")
    func entregados() {
        let dia = "2026-12-21"
        var tomas: [String: Toma] = [:]
        for m in Turno.mediodia.medicamentos { tomas[toma(dia, .mediodia, m).id] = toma(dia, .mediodia, m) }
        let ids = ["recordatorio_2026-12-21_mediodia_1", "recordatorio_2026-12-21_manana_1", "toma_ABC"]
        #expect(PlanAvisos.entregadosCumplidos(ids, tomas: tomas) == ["recordatorio_2026-12-21_mediodia_1"])
    }

    @Test("Texto del aviso de tomas de la pareja")
    func avisoAjeno() {
        let ahora = momento("2026-12-21 10:00", cal)
        let todas = Turno.manana.medicamentos.map { toma("2026-12-21", .manana, $0, hora: momento("2026-12-21 08:40", cal)) }
        let avisos = PlanAvisos.avisosAjenos(todas, ahora: ahora, calendario: cal)
        #expect(avisos == [AvisoAjeno(titulo: "Maite ha dado las pastillas de mañana",
                                      cuerpo: "Vetmedin, Terbasmin, Cardalis y Libeo a las 08:40.")])
        let ayer = PlanAvisos.avisosAjenos([toma("2026-12-20", .noche, .libeo, hora: momento("2026-12-21 09:00", cal))],
                                           ahora: ahora, calendario: cal)
        #expect(ayer.first?.titulo == "Maite ha dado pastillas de noche (ayer)")
    }
}
