import SwiftUI
import UIKit
import UserNotifications

struct AjustesView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.openURL) private var abrirURL

    @AppStorage(Claves.recordatoriosActivos, store: Store.shared.defaults) private var recordatorios = true
    @AppStorage(Claves.segundoAviso, store: Store.shared.defaults) private var segundoAviso = true
    @AppStorage(Turno.manana.claveHora, store: Store.shared.defaults) private var horaManana = Turno.manana.minutosPorDefecto
    @AppStorage(Turno.mediodia.claveHora, store: Store.shared.defaults) private var horaMediodia = Turno.mediodia.minutosPorDefecto
    @AppStorage(Turno.noche.claveHora, store: Store.shared.defaults) private var horaNoche = Turno.noche.minutosPorDefecto

    @State private var nombre = ""
    @State private var confirmarReinicio = false
    @State private var copiado = false
    @State private var mostrarCodigo = false

    private var nombreVacio: Bool { nombre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Tu nombre", text: $nombre)
                        .textContentType(.givenName)
                        .submitLabel(.done)
                        .onChange(of: nombre) { _, nuevo in store.cambiarNombre(nuevo) }
                } header: {
                    Text("Tu nombre")
                } footer: {
                    Text(nombreVacio ? "El nombre no puede quedar vacío; se mantiene \"\(store.nombre)\"."
                                     : "Aparece junto a las tomas que marques a partir de ahora.")
                }

                seccionAvisos

                if let grupo = store.grupo {
                    seccionCodigo(grupo)
                    seccionEstado(grupo)
                }

                Section {
                    Button("Cambiar de registro", role: .destructive) { confirmarReinicio = true }
                } footer: {
                    Text("No borra ninguna toma; solo desvincula este iPhone y vuelve a la pantalla inicial.")
                }
            }
            .navigationTitle("Ajustes")
            .onAppear { nombre = store.nombre }
            .onChange(of: [recordatorios ? 1 : 0, segundoAviso ? 1 : 0, horaManana, horaMediodia, horaNoche]) { _, _ in
                store.actualizarAvisos()
            }
            .confirmationDialog("¿Desvincular este iPhone?", isPresented: $confirmarReinicio, titleVisibility: .visible) {
                Button("Desvincular", role: .destructive) {
                    Task { await store.reiniciar() }
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                if store.cambiosPorEnviar > 0 {
                    Text("Hay cambios sin enviar que se perderán. Guarda antes el código si quieres volver a unirte al mismo registro.")
                } else {
                    Text("Guarda antes el código si quieres volver a unirte al mismo registro.")
                }
            }
        }
    }

    // MARK: Secciones

    private var seccionAvisos: some View {
        Section {
            if store.permisoAvisos == .denied {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Las notificaciones de Rayco están desactivadas", systemImage: "bell.slash")
                        .foregroundStyle(.orange)
                    Button("Activarlas en Ajustes del iPhone") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                            abrirURL(url)
                        }
                    }
                }
            }
            Toggle("Recordatorios", isOn: $recordatorios)
            if recordatorios {
                DatePicker(Turno.manana.titulo, selection: hora($horaManana), displayedComponents: .hourAndMinute)
                DatePicker(Turno.mediodia.titulo, selection: hora($horaMediodia), displayedComponents: .hourAndMinute)
                DatePicker(Turno.noche.titulo, selection: hora($horaNoche), displayedComponents: .hourAndMinute)
                Toggle("Segundo aviso una hora después", isOn: $segundoAviso)
            }
        } header: {
            Text("Avisos en este iPhone")
        } footer: {
            Text("Si el turno ya consta como dado cuando el iPhone sincroniza, el aviso se anula. Cada iPhone tiene sus propias horas.")
        }
    }

    private func seccionCodigo(_ grupo: Grupo) -> some View {
        Section {
            Button {
                withAnimation { mostrarCodigo.toggle() }
            } label: {
                LabeledContent("Código") {
                    Text(mostrarCodigo ? grupo.codigo : "Toca para mostrarlo")
                        .font(mostrarCodigo ? .system(.footnote, design: .monospaced) : .body)
                        .multilineTextAlignment(.trailing)
                        .textSelection(.enabled)
                }
            }
            .tint(.primary)
            ShareLink(item: store.mensajeInvitacion) {
                Label("Enviar código a mi pareja", systemImage: "square.and.arrow.up")
            }
            Button {
                UIPasteboard.general.string = grupo.codigo
                copiado = true
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    copiado = false
                }
            } label: {
                Label(copiado ? "Copiado" : "Copiar código", systemImage: copiado ? "checkmark" : "doc.on.doc")
                    .contentTransition(.symbolEffect(.replace))
            }
            .sensoryFeedback(.success, trigger: copiado) { _, nuevo in nuevo }
        } header: {
            Text("Código del registro")
        } footer: {
            Text("Quien tenga este código puede ver y marcar las tomas. Compártelo solo con tu pareja.")
        }
    }

    private func seccionEstado(_ grupo: Grupo) -> some View {
        Section("Estado") {
            LabeledContent("Proyecto de Firebase", value: grupo.proyecto)
            LabeledContent("Sincronización", value: EstadoSincronizacion(store: store).resumen)
            if let s = store.ultimaSync {
                LabeledContent("Última sincronización",
                               value: "\(Fechas.diaLegible(Fechas.clave(de: s))) a las \(Fechas.hora(s))")
            }
            LabeledContent("Versión", value: Self.version)
        }
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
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
