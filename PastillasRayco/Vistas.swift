import SwiftUI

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
                PestanasView()
            }
        }
        .onChange(of: fase, initial: true) { _, nueva in
            store.cambioDeFase(nueva)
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

// MARK: - Pestañas

enum Pestana: Hashable {
    case hoy, calendario, ajustes

    static var inicial: Pestana {
        switch Entorno.pantallaInicial {
        case "calendario", "dia": return .calendario
        case "ajustes": return .ajustes
        default: return .hoy
        }
    }
}

struct PestanasView: View {
    @State private var pestana = Pestana.inicial

    var body: some View {
        TabView(selection: $pestana) {
            Tab("Hoy", systemImage: "pills", value: .hoy) {
                HoyView()
            }
            Tab("Calendario", systemImage: "calendar", value: .calendario) {
                CalendarioView()
            }
            Tab("Ajustes", systemImage: "gearshape", value: .ajustes) {
                AjustesView()
            }
        }
    }
}

// MARK: - Hoy

struct HoyView: View {
    @EnvironmentObject private var store: Store
    @AppStorage(Claves.invitacionOculta, store: Store.shared.defaults) private var invitacionOculta = false

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { contexto in
                let ahora = contexto.date
                let hoy = Fechas.hoy(ahora)
                List {
                    if store.esCreador && !store.parejaActiva && !invitacionOculta {
                        seccionInvitar
                    }
                    if store.nombre.trimmingCharacters(in: .whitespaces).isEmpty {
                        Section {
                            Label("Escribe tu nombre en la pestaña Ajustes para que tu pareja vea quién ha dado cada pastilla.",
                                  systemImage: "person.crop.circle.badge.exclamationmark")
                        }
                    }
                    ForEach(Turno.allCases) { turno in
                        SeccionTurno(turno: turno, fecha: hoy, ahora: ahora)
                    }
                }
                .navigationTitle("Hoy")
                .navigationSubtitle(Fechas.diaCompleto(ahora))
                .refreshable { await store.sincronizar(completo: true, manual: true) }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        BotonSincronizacion()
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    AvisoConexion()
                }
            }
        }
    }

    private var seccionInvitar: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label("Invita a tu pareja", systemImage: "person.2.fill")
                    .font(.headline)
                Text("Envíale el código del registro y que lo pegue en \"Me ha invitado mi pareja\".")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
            ShareLink(item: store.mensajeInvitacion) {
                Label("Enviar código", systemImage: "square.and.arrow.up")
            }
            Button("Ocultar", role: .cancel) {
                withAnimation { invitacionOculta = true }
            }
            .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Estado de la sincronización

/// Botón de la barra de navegación con el estado de la sincronización.
struct BotonSincronizacion: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        Menu {
            Section(EstadoSincronizacion(store: store).detalle) {
                Button {
                    Task { await store.sincronizar(completo: true, manual: true) }
                } label: {
                    Label("Sincronizar ahora", systemImage: "arrow.triangle.2.circlepath")
                }
            }
        } label: {
            let estado = EstadoSincronizacion(store: store)
            if store.sincronizando {
                ProgressView()
                    .accessibilityLabel("Sincronizando")
            } else {
                Image(systemName: estado.icono)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(estado.problema ? Color.orange : Color.primary)
                    .accessibilityLabel(estado.resumen)
            }
        }
    }
}

/// Píldora flotante de cristal que aparece solo cuando no se puede sincronizar.
struct AvisoConexion: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        let estado = EstadoSincronizacion(store: store)
        if estado.problema {
            Button {
                Task { await store.sincronizar(completo: true, manual: true) }
            } label: {
                Label(estado.resumen, systemImage: estado.icono)
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.bottom, 8)
            .accessibilityHint("Toca dos veces para reintentar")
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

@MainActor
struct EstadoSincronizacion {
    let store: Store

    var problema: Bool {
        store.conexion != .alDia || store.cambiosPorEnviar > 0 && !store.sincronizando
    }

    var icono: String {
        switch store.conexion {
        case .sinConexion: return "icloud.slash"
        case .error: return "exclamationmark.icloud"
        case .alDia: return store.cambiosPorEnviar > 0 ? "icloud.and.arrow.up" : "checkmark.icloud"
        }
    }

    private var pendientes: String {
        let n = store.cambiosPorEnviar
        return n == 1 ? "1 cambio por enviar" : "\(n) cambios por enviar"
    }

    var resumen: String {
        switch store.conexion {
        case .sinConexion:
            return store.cambiosPorEnviar > 0 ? "Sin conexión, \(pendientes)" : "Sin conexión"
        case .error:
            return "No se puede sincronizar"
        case .alDia:
            return store.cambiosPorEnviar > 0 ? Texto.primeraMayuscula(pendientes) : "Sincronizado"
        }
    }

    var detalle: String {
        var partes: [String] = []
        switch store.conexion {
        case .sinConexion: partes.append("Sin conexión.")
        case .error(let texto): partes.append(texto)
        case .alDia: break
        }
        if let s = store.ultimaSync {
            let dia = Fechas.clave(de: s) == Fechas.hoy() ? "" : "el \(Fechas.diaLegible(Fechas.clave(de: s)).lowercased()) "
            partes.append("Datos sincronizados \(dia)a las \(Fechas.hora(s)).")
        } else {
            partes.append("Aún no se ha sincronizado.")
        }
        if store.cambiosPorEnviar > 0 {
            partes.append("Hay \(pendientes); se enviarán solos al recuperar la conexión.")
        }
        return partes.joined(separator: " ")
    }
}

// MARK: - Bienvenida

struct BienvenidaView: View {
    @EnvironmentObject private var store: Store

    private enum Opcion { case crear, unirse }

    @State private var nombre = ""
    @State private var opcion: Opcion?
    @State private var proyecto = ""
    @State private var codigo = ""
    @FocusState private var enfocado: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var tamanoIcono: CGFloat = 64

    private var nombreValido: Bool { !nombre.trimmingCharacters(in: .whitespaces).isEmpty }

    private var puedeContinuar: Bool {
        switch opcion {
        case .crear: return nombreValido && !proyecto.isEmpty
        case .unirse: return nombreValido && !codigo.isEmpty
        case nil: return false
        }
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    Image("Perro")
                        .resizable()
                        .scaledToFit()
                        .frame(width: tamanoIcono * 1.6, height: tamanoIcono * 1.6)
                        .clipShape(RoundedRectangle(cornerRadius: tamanoIcono * 0.36, style: .continuous))
                        .accessibilityHidden(true)
                    Text("Pastillas de Rayco")
                        .font(.largeTitle.bold())
                    Text("Cuando uno marca las pastillas, el otro lo ve en su iPhone.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            Section {
                TextField("Por ejemplo, Fernando", text: $nombre)
                    .textContentType(.givenName)
                    .focused($enfocado)
            } header: {
                Text("Tu nombre")
            } footer: {
                Text("Es lo que verá tu pareja junto a cada toma.")
            }

            Section("¿Cómo empiezas?") {
                filaOpcion(.crear, titulo: "Empiezo yo",
                           detalle: "Solo uno de los dos. Necesitas el ID de tu proyecto de Firebase.",
                           icono: "plus.circle")
                filaOpcion(.unirse, titulo: "Me ha invitado mi pareja",
                           detalle: "Pega el código que te ha enviado desde su app.",
                           icono: "envelope.open")
            }

            if opcion == .crear {
                Section {
                    TextField("ID del proyecto", text: $proyecto, prompt: Text("rayco-pastillas-1a2b3"))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($enfocado)
                } header: {
                    Text("ID del proyecto de Firebase")
                } footer: {
                    Text("En Firebase: Configuración del proyecto, \"ID del proyecto\".")
                }
            }

            if opcion == .unirse {
                Section {
                    TextField("Código", text: $codigo, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.footnote, design: .monospaced))
                        .focused($enfocado)
                    PasteButton(payloadType: String.self) { textos in
                        codigo = textos.first ?? ""
                    }
                } header: {
                    Text("Código del registro")
                } footer: {
                    Text("Pega el mensaje entero si quieres: la app encuentra el código dentro.")
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            if opcion != nil {
                botonContinuar
            }
        }
        .animation(.default, value: opcion)
        .onAppear {
            nombre = store.nombre
            aplicarCodigoRecibido()
        }
        .onChange(of: store.codigoRecibido) { _, _ in aplicarCodigoRecibido() }
    }

    private var botonContinuar: some View {
        Button {
            enfocado = false
            Task {
                if opcion == .crear {
                    await store.crear(nombre: nombre, proyecto: proyecto)
                } else {
                    await store.unirse(nombre: nombre, codigo: codigo)
                }
            }
        } label: {
            HStack(spacing: 8) {
                if store.trabajando { ProgressView() }
                Text(opcion == .crear ? "Crear registro" : "Unirme")
                    .bold()
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .disabled(!puedeContinuar || store.trabajando)
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    private func aplicarCodigoRecibido() {
        if let c = store.codigoRecibido {
            codigo = c
            opcion = .unirse
        }
    }

    private func filaOpcion(_ valor: Opcion, titulo: String, detalle: String, icono: String) -> some View {
        Button {
            opcion = valor
        } label: {
            HStack(spacing: 12) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(titulo)
                            .foregroundStyle(.primary)
                        Text(detalle)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: icono)
                }
                Spacer(minLength: 0)
                if opcion == valor {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(opcion == valor ? .isSelected : [])
    }
}
