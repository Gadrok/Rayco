import SwiftUI

struct HistorialView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        NavigationStack {
            List {
                ForEach(Fechas.ultimosDias(14), id: \.self) { dia in
                    NavigationLink {
                        DiaView(fecha: dia).environmentObject(store)
                    } label: {
                        filaDia(dia)
                    }
                }
            }
            .navigationTitle("Últimos 14 días")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await store.refrescar(completo: true) }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { cerrar() } }
            }
        }
    }

    private func filaDia(_ dia: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Fechas.diaLegible(dia)).font(.headline)
            HStack(spacing: 14) {
                ForEach(Turno.allCases) { turno in
                    let dadas = turno.medicamentos.filter { store.toma(fecha: dia, turno: turno, medicamento: $0) != nil }.count
                    let total = turno.medicamentos.count
                    HStack(spacing: 4) {
                        Image(systemName: turno.icono)
                        Image(systemName: dadas == total ? "checkmark.circle.fill" : (dadas == 0 ? "xmark.circle" : "circle.lefthalf.filled"))
                    }
                    .font(.subheadline)
                    .foregroundStyle(dadas == total ? Color.green : (dadas == 0 ? Color.secondary : Color.orange))
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// Detalle de un día: permite corregir tomas de días anteriores.
struct DiaView: View {
    @EnvironmentObject private var store: Store
    let fecha: String

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ForEach(Turno.allCases) { turno in
                    TarjetaTurno(turno: turno, fecha: fecha)
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(Fechas.diaLegible(fecha))
    }
}
