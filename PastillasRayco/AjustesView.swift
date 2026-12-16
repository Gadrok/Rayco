import SwiftUI
import UIKit

struct AjustesView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var cerrar

    @AppStorage("nombre") private var nombre = ""
    @AppStorage("recordatoriosActivos") private var recordatorios = true
    @AppStorage("segundoAviso") private var segundoAviso = true
    @AppStorage(Turno.manana.claveHora) private var horaManana = Turno.manana.minutosPorDefecto
    @AppStorage(Turno.mediodia.claveHora) private var horaMediodia = Turno.mediodia.minutosPorDefecto
    @AppStorage(Turno.noche.claveHora) private var horaNoche = Turno.noche.minutosPorDefecto

    @State private var confirmarReinicio = false
    @State private var copiado = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Tu nombre", text: $nombre)
                } header: {
                    Text("Tu nombre")
                } footer: {
                    Text("Aparece junto a las tomas que marques a partir de ahora.")
                }

                Section {
                    Toggle("Recordatorios", isOn: $recordatorios)
                    if recordatorios {
                        DatePicker("Mañana", selection: hora($horaManana), displayedComponents: .hourAndMinute)
                        DatePicker("Mediodía", selection: hora($horaMediodia), displayedComponents: .hourAndMinute)
                        DatePicker("Noche", selection: hora($horaNoche), displayedComponents: .hourAndMinute)
                        Toggle("Segundo aviso una hora después", isOn: $segundoAviso)
                    }
                } header: {
                    Text("Avisos en este iPhone")
                } footer: {
                    Text("Si el turno ya consta como dado cuando el iPhone sincroniza, el aviso se anula. Cada iPhone tiene sus propias horas.")
                }

                if let grupo = store.grupo {
                    Section {
                        Text(grupo.codigo)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                        ShareLink(item: store.mensajeInvitacion) {
                            Label("Enviar código a mi pareja", systemImage: "square.and.arrow.up")
                        }
                        Button {
                            UIPasteboard.general.string = grupo.codigo
                            copiado = true
                        } label: {
                            Label(copiado ? "Copiado" : "Copiar código", systemImage: copiado ? "checkmark" : "doc.on.doc")
                        }
                    } header: {
                        Text("Código del registro")
                    } footer: {
                        Text("Quien tenga este código puede ver y marcar las tomas. Compártelo solo con tu pareja.")
                    }

                    Section("Estado") {
                        LabeledContent("Proyecto Firebase", value: grupo.proyecto)
                        if let s = store.ultimaSync {
                            LabeledContent("Última sincronización", value: Fechas.hora(s))
                        }
                    }
                }

                Section {
                    Button("Cambiar de registro", role: .destructive) { confirmarReinicio = true }
                } footer: {
                    Text("No borra ninguna toma; solo desvincula este iPhone y vuelve a la pantalla inicial.")
                }
            }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Hecho") { cerrar() } }
            }
            .onChange(of: recordatorios) { _, _ in Avisos.reprogramar(tomas: store.tomas) }
            .onChange(of: segundoAviso) { _, _ in Avisos.reprogramar(tomas: store.tomas) }
            .onChange(of: horaManana) { _, _ in Avisos.reprogramar(tomas: store.tomas) }
            .onChange(of: horaMediodia) { _, _ in Avisos.reprogramar(tomas: store.tomas) }
            .onChange(of: horaNoche) { _, _ in Avisos.reprogramar(tomas: store.tomas) }
            .confirmationDialog("¿Desvincular este iPhone?", isPresented: $confirmarReinicio, titleVisibility: .visible) {
                Button("Desvincular", role: .destructive) {
                    cerrar()
                    store.reiniciar()
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Guarda antes el código si quieres volver a unirte al mismo registro.")
            }
        }
    }

    private func hora(_ minutos: Binding<Int>) -> Binding<Date> {
        Binding<Date>(
            get: {
                Calendar.current.date(bySettingHour: minutos.wrappedValue / 60,
                                      minute: minutos.wrappedValue % 60,
                                      second: 0, of: Date()) ?? Date()
            },
            set: { nueva in
                let c = Calendar.current.dateComponents([.hour, .minute], from: nueva)
                minutos.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            }
        )
    }
}
