import SwiftUI

/// Pestaña Calendario: los últimos 14 días. Desde cada día se pueden corregir las tomas.
struct CalendarioView: View {
    @EnvironmentObject private var store: Store
    @State private var ruta: [String] = CalendarioView.rutaInicial

    /// Para las capturas: abre directamente el día de ayer.
    private static var rutaInicial: [String] {
        Entorno.pantallaInicial == "dia" ? Array(Fechas.ultimosDias(2).suffix(1)) : []
    }

    var body: some View {
        NavigationStack(path: $ruta) {
            TimelineView(.everyMinute) { contexto in
                let ahora = contexto.date
                List(Fechas.ultimosDias(store.diasHistorial, desde: ahora), id: \.self) { dia in
                    NavigationLink(value: dia) {
                        FilaDia(fecha: dia, ahora: ahora)
                    }
                }
                .navigationTitle("Calendario")
                .navigationSubtitle("Últimos \(store.diasHistorial) días")
                .refreshable { await store.sincronizar(completo: true, manual: true) }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        BotonSincronizacion()
                    }
                }
            }
            .navigationDestination(for: String.self) { dia in
                DiaView(fecha: dia)
            }
        }
    }
}

struct FilaDia: View {
    @EnvironmentObject private var store: Store
    let fecha: String
    let ahora: Date

    var body: some View {
        let estados = Turno.allCases.map { store.estadoTurno($0, fecha: fecha, ahora: ahora) }
        VStack(alignment: .leading, spacing: 6) {
            Text(Fechas.diaLegible(fecha, ahora: ahora))
                .font(.headline)
            // Con letra muy grande, los tres turnos pasan a ir uno debajo de otro.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { indicadores(estados) }
                VStack(alignment: .leading, spacing: 4) { indicadores(estados) }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Fechas.diaLegible(fecha, ahora: ahora))
        .accessibilityValue(estados.map(textoAccesible).joined(separator: ", "))
    }

    private func indicadores(_ estados: [EstadoTurno]) -> some View {
        ForEach(estados, id: \.turno) { estado in
            HStack(spacing: 4) {
                Image(systemName: estado.turno.icono)
                    .foregroundStyle(.secondary)
                Image(systemName: icono(estado))
                    .foregroundStyle(color(estado))
            }
            .font(.subheadline)
        }
    }

    private func icono(_ e: EstadoTurno) -> String {
        if e.completo { return "checkmark.circle.fill" }
        if e.dadas.isEmpty { return e.atrasado ? "xmark.circle.fill" : "circle" }
        return "circle.lefthalf.filled"
    }

    private func color(_ e: EstadoTurno) -> Color {
        if e.completo { return .green }
        if e.atrasado { return e.dadas.isEmpty ? .red : .orange }
        return .secondary
    }

    private func textoAccesible(_ e: EstadoTurno) -> String {
        let turno = e.turno.titulo.lowercased()
        if e.completo { return "\(turno) completo" }
        if e.dadas.isEmpty { return e.atrasado ? "\(turno) sin dar" : "\(turno) pendiente" }
        return "\(turno) \(e.dadas.count) de \(e.turno.medicamentos.count)"
    }
}

/// Detalle de un día: permite corregir tomas de días anteriores.
struct DiaView: View {
    @EnvironmentObject private var store: Store
    let fecha: String

    var body: some View {
        TimelineView(.everyMinute) { contexto in
            let ahora = contexto.date
            List {
                ForEach(Turno.allCases) { turno in
                    SeccionTurno(turno: turno, fecha: fecha, ahora: ahora)
                }
                if fecha < Fechas.hoy(ahora) {
                    Section {
                    } footer: {
                        Text("Las pastillas que marques aquí se guardan con la hora prevista de cada turno.")
                    }
                }
            }
            .navigationTitle(Fechas.diaLegible(fecha, ahora: ahora))
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await store.sincronizar(completo: true, manual: true) }
        }
    }
}
