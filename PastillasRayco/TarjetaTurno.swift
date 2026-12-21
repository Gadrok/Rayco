import SwiftUI

/// Sección de la lista con las pastillas de un turno en un día. Se usa en Hoy y en el detalle de cada día.
struct SeccionTurno: View {
    @EnvironmentObject private var store: Store
    let turno: Turno
    let fecha: String
    let ahora: Date

    @State private var aDesmarcar: Medicamento?
    @State private var pulsos = 0
    @State private var tipoPulso: SensoryFeedback = .success

    var body: some View {
        let estado = store.estadoTurno(turno, fecha: fecha, ahora: ahora)
        Section {
            ForEach(turno.medicamentos) { med in
                fila(med)
            }
            if !estado.completo {
                Button {
                    vibrar(.success)
                    store.marcar(turno.medicamentos, turno: turno, fecha: fecha)
                } label: {
                    Label(estado.dadas.isEmpty ? "He dado todas" : "Marcar las que faltan",
                          systemImage: "checkmark.circle")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(estado.atrasado ? Color.orange : Color.accentColor)
                .controlSize(.large)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 4, trailing: 0))
            }
        } header: {
            CabeceraTurno(estado: estado)
        }
        .headerProminence(.increased)
        .sensoryFeedback(trigger: pulsos) { _, _ in tipoPulso }
        .confirmationDialog(aDesmarcar.map { "¿Desmarcar \($0.nombre)?" } ?? "",
                            isPresented: Binding(get: { aDesmarcar != nil },
                                                 set: { if !$0 { aDesmarcar = nil } }),
                            titleVisibility: .visible,
                            presenting: aDesmarcar) { med in
            Button("Desmarcar", role: .destructive) {
                vibrar(.warning)
                store.desmarcar(med, turno: turno, fecha: fecha)
            }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("Volverá a aparecer como pendiente en los dos iPhone.")
        }
    }

    private func vibrar(_ tipo: SensoryFeedback) {
        tipoPulso = tipo
        pulsos += 1
    }

    private func fila(_ med: Medicamento) -> some View {
        let toma = store.toma(fecha: fecha, turno: turno, medicamento: med)
        let pendienteDeEnvio = store.pendienteDeEnvio(Toma.clave(fecha: fecha, turno: turno, medicamento: med))
        return Button {
            if toma != nil {
                aDesmarcar = med
            } else {
                vibrar(.impact(weight: .medium))
                store.marcar([med], turno: turno, fecha: fecha)
            }
        } label: {
            FilaMedicamento(medicamento: med, toma: toma, pendienteDeEnvio: pendienteDeEnvio)
        }
        .buttonStyle(.plain)
        .accessibilityHint(toma == nil ? "Toca dos veces para marcarla como dada"
                                       : "Toca dos veces para desmarcarla")
    }
}

struct FilaMedicamento: View {
    let medicamento: Medicamento
    let toma: Toma?
    let pendienteDeEnvio: Bool

    private var detalle: String? {
        guard let toma else { return nil }
        if let hora = toma.hora { return "\(toma.dadoPor) a las \(Fechas.hora(hora))" }
        return toma.dadoPor
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: toma != nil ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(toma != nil ? Color.green : Color.secondary)
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(medicamento.nombre)
                    .foregroundStyle(.primary)
                if let detalle {
                    Text(detalle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if pendienteDeEnvio {
                Image(systemName: "icloud.and.arrow.up")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .animation(.snappy, value: toma != nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(medicamento.nombre)
        .accessibilityValue(valorAccesible)
        .accessibilityAddTraits(toma != nil ? .isSelected : [])
    }

    private var valorAccesible: String {
        guard let detalle else { return "Pendiente" }
        return "Dada por " + detalle + (pendienteDeEnvio ? ", pendiente de enviar" : "")
    }
}

struct CabeceraTurno: View {
    let estado: EstadoTurno

    private var color: Color {
        if estado.completo { return .green }
        if estado.atrasado { return .orange }
        return .secondary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Label {
                    Text(estado.turno.titulo)
                        .foregroundStyle(Color.primary)
                } icon: {
                    Image(systemName: estado.turno.icono)
                        .foregroundStyle(estado.completo ? Color.green : (estado.atrasado ? Color.orange : Color.accentColor))
                }
                .font(.title3.bold())
                Spacer(minLength: 8)
                if estado.completo {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                        .accessibilityHidden(true)
                }
            }
            Text(estado.texto)
                .font(.subheadline)
                .foregroundStyle(color)
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
