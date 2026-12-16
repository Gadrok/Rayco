import SwiftUI

struct TarjetaTurno: View {
    @EnvironmentObject private var store: Store
    let turno: Turno
    let fecha: String

    @State private var confirmar = false
    @State private var aDesmarcar: Medicamento?

    private var dadas: [Toma] {
        turno.medicamentos.compactMap { store.toma(fecha: fecha, turno: turno, medicamento: $0) }
    }

    private var completo: Bool { dadas.count == turno.medicamentos.count }

    private var atrasado: Bool {
        guard !completo, fecha == Fechas.hoy else { return false }
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let ahora = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        return ahora > Ajustes.minutos(turno) + 30
    }

    private var colorEstado: Color {
        if completo { return .green }
        if atrasado { return .orange }
        return .accentColor
    }

    private var textoEstado: String {
        if completo {
            let personas = Array(Set(dadas.map(\.dadoPor))).sorted()
            let ultima = dadas.map(\.hora).max() ?? Date()
            return "Dadas por \(Avisos.lista(personas)) a las \(Fechas.hora(ultima))"
        }
        if dadas.isEmpty {
            return atrasado ? "Pendiente (hora prevista \(Fechas.textoMinutos(Ajustes.minutos(turno))))"
                            : "Pendiente · \(Fechas.textoMinutos(Ajustes.minutos(turno)))"
        }
        return "Faltan \(turno.medicamentos.count - dadas.count) de \(turno.medicamentos.count)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: turno.icono)
                    .font(.title2)
                    .foregroundStyle(colorEstado)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(turno.titulo).font(.headline)
                    Text(textoEstado).font(.subheadline).foregroundStyle(Color.secondary)
                }
                Spacer()
                if completo {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title)
                        .foregroundStyle(Color.green)
                }
            }

            Divider()

            ForEach(turno.medicamentos, id: \.self) { med in
                fila(med)
            }

            if !completo {
                Button {
                    Task { await store.marcar(turno.medicamentos, turno: turno, fecha: fecha) }
                } label: {
                    Label(dadas.isEmpty ? "He dado todas" : "Marcar las que faltan",
                          systemImage: "checkmark.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(atrasado ? Color.orange : Color.accentColor)
                .controlSize(.large)
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemGroupedBackground)))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(completo ? Color.green.opacity(0.6) : (atrasado ? Color.orange : Color.clear), lineWidth: 2)
        )
        .confirmationDialog("¿Desmarcar esta pastilla?",
                            isPresented: $confirmar,
                            titleVisibility: .visible,
                            presenting: aDesmarcar) { med in
            Button("Desmarcar \(med.nombre)", role: .destructive) {
                Task { await store.desmarcar(med, turno: turno, fecha: fecha) }
            }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("Volverá a aparecer como pendiente en los dos iPhone.")
        }
    }

    private func fila(_ med: Medicamento) -> some View {
        let toma = store.toma(fecha: fecha, turno: turno, medicamento: med)
        return Button {
            if toma != nil {
                aDesmarcar = med
                confirmar = true
            } else {
                Task { await store.marcar([med], turno: turno, fecha: fecha) }
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: toma != nil ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(toma != nil ? Color.green : Color.secondary)
                Text(med.nombre)
                    .foregroundStyle(Color.primary)
                    .strikethrough(toma != nil, color: Color.secondary)
                Spacer()
                if let toma {
                    Text("\(toma.dadoPor) · \(Fechas.hora(toma.hora))")
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
