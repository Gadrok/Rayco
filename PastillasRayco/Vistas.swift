import SwiftUI
import UIKit

// MARK: - Raíz

struct RaizView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.scenePhase) private var fase

    var body: some View {
        Group {
            switch store.estado {
            case .sinConfigurar:
                BienvenidaView()
            case .listo:
                PrincipalView()
            }
        }
        .task {
            Avisos.pedirPermiso()
            await store.refrescar(completo: true)
        }
        .onChange(of: fase) { _, nueva in
            switch nueva {
            case .active:
                Task { await store.refrescar(completo: true) }
            case .background:
                Fondo.programar()
            default:
                break
            }
        }
        .onOpenURL { url in store.abrir(url) }
        .alert("Aviso", isPresented: Binding(
            get: { store.avisoError != nil },
            set: { if !$0 { store.avisoError = nil } }
        )) {
            Button("Vale", role: .cancel) {}
        } message: {
            Text(store.avisoError ?? "")
        }
    }
}

// MARK: - Bienvenida

struct BienvenidaView: View {
    @EnvironmentObject private var store: Store

    private enum Opcion { case crear, unirse }

    @State private var nombre = UserDefaults.standard.string(forKey: "nombre") ?? ""
    @State private var opcion: Opcion?
    @State private var proyecto = ""
    @State private var codigo = ""
    @FocusState private var enfocado: Bool

    private var nombreValido: Bool { !nombre.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(spacing: 10) {
                    Image(systemName: "pawprint.circle.fill")
                        .font(.system(size: 72))
                        .foregroundStyle(Color.orange)
                    Text("Pastillas de Rayco")
                        .font(.largeTitle.bold())
                    Text("Cuando uno marca las pastillas, el otro lo ve en su iPhone.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 30)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Tu nombre").font(.headline)
                    TextField("Por ejemplo, Fernando", text: $nombre)
                        .textFieldStyle(.roundedBorder)
                        .textContentType(.givenName)
                        .focused($enfocado)
                    Text("Es lo que verá tu pareja junto a cada toma.")
                        .font(.caption).foregroundStyle(Color.secondary)
                }

                botonOpcion(.crear, titulo: "Empiezo yo",
                            detalle: "Solo uno de los dos. Necesitas el ID de tu proyecto de Firebase.",
                            icono: "plus.circle.fill")

                if opcion == .crear {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("ID del proyecto (ej. rayco-pastillas-1a2b3)", text: $proyecto)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($enfocado)
                        Text("Firebase, Configuración del proyecto, \"ID del proyecto\".")
                            .font(.caption).foregroundStyle(Color.secondary)
                        botonAccion("Crear registro", activo: nombreValido && !proyecto.isEmpty) {
                            await store.crear(nombre: nombre, proyecto: proyecto)
                        }
                    }
                }

                botonOpcion(.unirse, titulo: "Me ha invitado mi pareja",
                            detalle: "Pega el código que te ha enviado desde su app.",
                            icono: "envelope.open.fill")

                if opcion == .unirse {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            TextField("Código", text: $codigo, axis: .vertical)
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.system(.footnote, design: .monospaced))
                                .focused($enfocado)
                            Button {
                                codigo = UIPasteboard.general.string ?? ""
                            } label: {
                                Image(systemName: "doc.on.clipboard")
                            }
                            .buttonStyle(.bordered)
                        }
                        botonAccion("Unirme", activo: nombreValido && !codigo.isEmpty) {
                            await store.unirse(nombre: nombre, codigo: codigo)
                        }
                    }
                }
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { aplicarCodigoRecibido() }
        .onChange(of: store.codigoRecibido) { _, _ in aplicarCodigoRecibido() }
    }

    private func aplicarCodigoRecibido() {
        if let c = store.codigoRecibido {
            codigo = c
            opcion = .unirse
        }
    }

    private func botonOpcion(_ valor: Opcion, titulo: String, detalle: String, icono: String) -> some View {
        Button {
            withAnimation { opcion = valor }
        } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: icono).font(.title2)
                VStack(alignment: .leading, spacing: 4) {
                    Text(titulo).font(.headline)
                    Text(detalle).font(.subheadline).multilineTextAlignment(.leading).opacity(0.85)
                }
                Spacer(minLength: 0)
                Image(systemName: opcion == valor ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(opcion == valor ? Color.accentColor : Color.secondary)
            }
            .padding()
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.accentColor.opacity(opcion == valor ? 0.18 : 0.07)))
        }
        .buttonStyle(.plain)
    }

    private func botonAccion(_ titulo: String, activo: Bool, accion: @escaping () async -> Void) -> some View {
        Button {
            enfocado = false
            Task { await accion() }
        } label: {
            HStack {
                if store.trabajando { ProgressView().tint(Color.white) }
                Text(titulo).bold()
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(!activo || store.trabajando)
    }
}

// MARK: - Pantalla principal

struct PrincipalView: View {
    @EnvironmentObject private var store: Store
    @State private var mostrarAjustes = false
    @State private var mostrarHistorial = false
    @AppStorage("invitacionOculta") private var invitacionOculta = false
    private let reloj = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    private var parejaActiva: Bool {
        store.tomas.values.contains { $0.dadoPor != store.nombre }
    }

    var body: some View {
        let hoy = Fechas.hoy
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    cabecera
                    if store.esCreador && !parejaActiva && !invitacionOculta {
                        tarjetaInvitar
                    }
                    ForEach(Turno.allCases) { turno in
                        TarjetaTurno(turno: turno, fecha: hoy)
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Rayco")
            .refreshable { await store.refrescar(completo: true) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { mostrarHistorial = true } label: { Image(systemName: "calendar") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { mostrarAjustes = true } label: { Image(systemName: "gearshape") }
                }
            }
            .sheet(isPresented: $mostrarAjustes) { AjustesView().environmentObject(store) }
            .sheet(isPresented: $mostrarHistorial) { HistorialView().environmentObject(store) }
            .onReceive(reloj) { _ in Task { await store.refrescar() } }
        }
    }

    private var cabecera: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(Fechas.formatoDia.string(from: Date()).capitalized(with: Locale(identifier: "es_ES")))
                    .font(.headline)
                if let sync = store.ultimaSync {
                    Text("Sincronizado a las \(Fechas.hora(sync))")
                        .font(.caption).foregroundStyle(Color.secondary)
                }
            }
            Spacer()
            if store.trabajando { ProgressView() }
        }
    }

    private var tarjetaInvitar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "person.2.fill").font(.title2)
                Text("Invita a tu pareja").font(.headline)
                Spacer()
                Button { invitacionOculta = true } label: { Image(systemName: "xmark") }
            }
            Text("Envíale el código; ella lo pega en \"Me ha invitado mi pareja\".")
                .font(.subheadline).opacity(0.9)
            ShareLink(item: store.mensajeInvitacion) {
                Label("Enviar código", systemImage: "square.and.arrow.up")
                    .bold()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.25)))
            }
        }
        .padding()
        .foregroundStyle(Color.white)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.orange))
    }
}
