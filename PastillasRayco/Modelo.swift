import Foundation

// MARK: - Medicación y turnos

enum Medicamento: String, CaseIterable, Codable, Hashable, Identifiable {
    case vetmedin, terbasmin, cardalis, libeo

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .vetmedin: return "Vetmedin"
        case .terbasmin: return "Terbasmin"
        case .cardalis: return "Cardalis"
        case .libeo: return "Libeo"
        }
    }
}

enum Turno: String, CaseIterable, Identifiable, Codable, Hashable {
    case manana, mediodia, noche

    var id: String { rawValue }

    var titulo: String {
        switch self {
        case .manana: return "Mañana"
        case .mediodia: return "Mediodía"
        case .noche: return "Noche"
        }
    }

    var icono: String {
        switch self {
        case .manana: return "sunrise.fill"
        case .mediodia: return "sun.max.fill"
        case .noche: return "moon.stars.fill"
        }
    }

    /// Pauta de Rayco. Para cambiarla, solo hay que tocar esta lista.
    var medicamentos: [Medicamento] {
        switch self {
        case .manana: return [.vetmedin, .terbasmin, .cardalis, .libeo]
        case .mediodia: return [.vetmedin, .terbasmin]
        case .noche: return [.vetmedin, .terbasmin, .libeo]
        }
    }

    /// Hora por defecto del recordatorio, en minutos desde medianoche.
    var minutosPorDefecto: Int {
        switch self {
        case .manana: return 8 * 60 + 30
        case .mediodia: return 14 * 60 + 30
        case .noche: return 21 * 60 + 30
        }
    }

    var claveHora: String { "hora_\(rawValue)" }
}

/// Una toma registrada: un medicamento concreto, de un turno, de un día.
/// En Firestore se guarda en hogares/{clave}/tomas/{fecha_turno_medicamento}
/// con los campos fecha, turno, medicamento, dadoPor y hora (no cambiar: la versión anterior lee lo mismo).
struct Toma: Identifiable, Equatable, Codable {
    let fecha: String          // yyyy-MM-dd
    let turno: Turno
    let medicamento: Medicamento
    let dadoPor: String
    /// Momento de la toma. Puede faltar si el documento trae una hora ilegible.
    let hora: Date?
    /// Marca de tiempo del documento en Firestore (updateTime). No es un campo del documento:
    /// sirve para no borrar una toma que otra persona ha vuelto a registrar mientras tanto.
    var actualizada: String?

    var id: String { Toma.clave(fecha: fecha, turno: turno, medicamento: medicamento) }

    /// Identifica esta versión concreta de la toma: cambia si alguien la desmarca y la vuelve a marcar.
    var huella: String {
        "\(id)|\(hora.map { String(Int($0.timeIntervalSince1970.rounded(.down))) } ?? "-")"
    }

    static func clave(fecha: String, turno: Turno, medicamento: Medicamento) -> String {
        "\(fecha)_\(turno.rawValue)_\(medicamento.rawValue)"
    }
}

/// Estado de un turno en un día, calculado a partir de las tomas.
struct EstadoTurno: Equatable {
    let turno: Turno
    let dadas: [Toma]
    let completo: Bool
    let atrasado: Bool
    let minutosPrevistos: Int
    private let calendario: Calendar

    init(turno: Turno, fecha: String, tomas: [String: Toma], ahora: Date, minutosPrevistos: Int,
         calendario: Calendar = Fechas.calendario) {
        self.turno = turno
        self.minutosPrevistos = minutosPrevistos
        self.calendario = calendario
        dadas = turno.medicamentos.compactMap { tomas[Toma.clave(fecha: fecha, turno: turno, medicamento: $0)] }
        completo = dadas.count == turno.medicamentos.count
        if completo {
            atrasado = false
        } else if fecha == Fechas.clave(de: ahora, calendario: calendario) {
            let c = calendario.dateComponents([.hour, .minute], from: ahora)
            atrasado = (c.hour ?? 0) * 60 + (c.minute ?? 0) > minutosPrevistos + 30
        } else {
            // Un día ya pasado con tomas sin marcar también cuenta como atrasado.
            atrasado = fecha < Fechas.clave(de: ahora, calendario: calendario)
        }
    }

    var faltan: Int { turno.medicamentos.count - dadas.count }

    var texto: String {
        if completo {
            let personas = Array(Set(dadas.map(\.dadoPor))).sorted()
            if let ultima = dadas.compactMap(\.hora).max() {
                return "Dadas por \(Texto.lista(personas)) a las \(Fechas.hora(ultima, calendario: calendario))"
            }
            return "Dadas por \(Texto.lista(personas))"
        }
        if dadas.isEmpty {
            return atrasado ? "Sin dar, prevista a las \(Fechas.textoMinutos(minutosPrevistos))"
                            : "Prevista a las \(Fechas.textoMinutos(minutosPrevistos))"
        }
        return "Faltan \(faltan) de \(turno.medicamentos.count)"
    }
}

/// Grupo compartido: proyecto de Firebase + clave secreta del hogar.
/// El código que se comparte con la pareja tiene la forma "proyecto:clave".
struct Grupo: Equatable {
    let proyecto: String
    let secreto: String

    var codigo: String { "\(proyecto):\(secreto)" }
    var enlace: String { "rayco://unir?c=\(codigo)" }

    init(proyecto: String, secreto: String) {
        self.proyecto = proyecto
        self.secreto = secreto
    }

    /// Acepta el código suelto, el enlace rayco:// o un mensaje que contenga el código.
    init?(codigo texto: String) {
        let limpio = (texto.removingPercentEncoding ?? texto)
        let patron = "([a-z0-9-]{4,40}):([A-Za-z0-9]{32,64})"
        guard let regex = try? NSRegularExpression(pattern: patron),
              let m = regex.firstMatch(in: limpio, range: NSRange(limpio.startIndex..., in: limpio)),
              let r1 = Range(m.range(at: 1), in: limpio),
              let r2 = Range(m.range(at: 2), in: limpio)
        else { return nil }
        self.init(proyecto: String(limpio[r1]), secreto: String(limpio[r2]))
    }

    static func esProyectoValido(_ p: String) -> Bool {
        p.range(of: "^[a-z0-9-]{4,40}$", options: .regularExpression) != nil
    }

    static func nuevo(proyecto: String) -> Grupo {
        let letras = Array("abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        var generador = SystemRandomNumberGenerator()
        let secreto = String((0..<40).map { _ in letras.randomElement(using: &generador)! })
        return Grupo(proyecto: proyecto, secreto: secreto)
    }

    static func guardado(en defaults: UserDefaults) -> Grupo? {
        defaults.string(forKey: Claves.grupo).flatMap { Grupo(codigo: $0) }
    }
}

// MARK: - Fechas

/// Todas las fechas se calculan con el calendario gregoriano y la zona horaria actual del iPhone,
/// consultada en cada llamada (así un cambio de zona horaria o de día se aplica al momento).
enum Fechas {
    static var calendario: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        c.locale = Locale(identifier: "es_ES")
        return c
    }

    static func clave(de fecha: Date, calendario cal: Calendar = calendario) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: fecha)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func hoy(_ ahora: Date = Date(), calendario cal: Calendar = calendario) -> String {
        clave(de: ahora, calendario: cal)
    }

    /// Medianoche del día indicado por la clave yyyy-MM-dd.
    static func fecha(deClave clave: String, calendario cal: Calendar = calendario) -> Date? {
        let partes = clave.split(separator: "-").compactMap { Int($0) }
        guard partes.count == 3 else { return nil }
        return cal.date(from: DateComponents(year: partes[0], month: partes[1], day: partes[2]))
    }

    /// Clave del día que está `dias` días después (o antes, si es negativo) de `clave`.
    static func dia(_ clave: String, mas dias: Int, calendario cal: Calendar = calendario) -> String? {
        guard let f = fecha(deClave: clave, calendario: cal),
              let d = cal.date(byAdding: .day, value: dias, to: f) else { return nil }
        return self.clave(de: d, calendario: cal)
    }

    /// Claves de los últimos `n` días, empezando por hoy.
    static func ultimosDias(_ n: Int, desde ahora: Date = Date(), calendario cal: Calendar = calendario) -> [String] {
        let inicio = hoy(ahora, calendario: cal)
        return (0..<n).compactMap { dia(inicio, mas: -$0, calendario: cal) }
    }

    /// Fecha y hora de un turno en un día concreto. Respeta los cambios de horario de verano
    /// (no suma minutos a la medianoche, sino que fija la hora del reloj).
    static func fechaHora(dia clave: String, minutos: Int, calendario cal: Calendar = calendario) -> Date? {
        let diasExtra = minutos / (24 * 60)
        let resto = minutos % (24 * 60)
        guard let base = fecha(deClave: clave, calendario: cal),
              let dia = cal.date(byAdding: .day, value: diasExtra, to: base) else { return nil }
        return cal.date(bySettingHour: resto / 60, minute: resto % 60, second: 0, of: dia)
    }

    static func hora(_ fecha: Date, calendario cal: Calendar = calendario) -> String {
        let c = cal.dateComponents([.hour, .minute], from: fecha)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// "Lunes 21 de diciembre" (solo la primera letra en mayúscula).
    static func diaCompleto(_ fecha: Date, calendario cal: Calendar = calendario) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.calendar = cal
        f.timeZone = cal.timeZone
        f.dateFormat = "EEEE d 'de' MMMM"
        return Texto.primeraMayuscula(f.string(from: fecha))
    }

    /// "Hoy", "Ayer" o "Lunes 21 de diciembre".
    static func diaLegible(_ clave: String, ahora: Date = Date(), calendario cal: Calendar = calendario) -> String {
        let claveHoy = hoy(ahora, calendario: cal)
        if clave == claveHoy { return "Hoy" }
        if clave == dia(claveHoy, mas: -1, calendario: cal) { return "Ayer" }
        guard let f = fecha(deClave: clave, calendario: cal) else { return clave }
        return diaCompleto(f, calendario: cal)
    }

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// Fecha en formato RFC 3339 para Firestore.
    static func aISO(_ fecha: Date) -> String { iso.string(from: fecha) }

    /// Firestore devuelve hasta nanosegundos; se descartan los decimales antes de leerla.
    static func desdeISO(_ texto: String) -> Date? {
        let sinDecimales = texto.replacingOccurrences(of: "\\.[0-9]+", with: "", options: .regularExpression)
        return iso.date(from: sinDecimales)
    }

    static func textoMinutos(_ minutos: Int) -> String {
        String(format: "%02d:%02d", (minutos / 60) % 24, minutos % 60)
    }

    /// Quita las fracciones de segundo (Firestore las descarta al guardar).
    static func alSegundo(_ fecha: Date) -> Date {
        Date(timeIntervalSince1970: fecha.timeIntervalSince1970.rounded(.down))
    }
}

enum Texto {
    static func lista(_ elementos: [String]) -> String {
        switch elementos.count {
        case 0: return ""
        case 1: return elementos[0]
        default: return elementos.dropLast().joined(separator: ", ") + " y " + elementos.last!
        }
    }

    static func primeraMayuscula(_ texto: String) -> String {
        guard let primera = texto.first else { return texto }
        return String(primera).uppercased(with: Locale(identifier: "es_ES")) + texto.dropFirst()
    }
}

// MARK: - Ajustes locales (no se sincronizan)

/// Nombres de las claves de UserDefaults. Son las mismas que en la versión anterior.
enum Claves {
    static let nombre = "nombre"
    static let grupo = "grupo"
    static let esCreador = "esCreador"
    static let recordatoriosActivos = "recordatoriosActivos"
    static let segundoAviso = "segundoAviso"
    static let invitacionOculta = "invitacionOculta"
    static let primeraSyncHecha = "primeraSyncHecha"
    static let tomasConocidasAntiguas = "tomasConocidas"
    // Nuevas en la versión 2
    static let huellasConocidas = "huellasConocidas"
    static let registro = "registro"
    static let ultimaSync = "ultimaSync"
}

struct Ajustes {
    let defaults: UserDefaults

    func minutos(_ turno: Turno) -> Int {
        (defaults.object(forKey: turno.claveHora) as? Int) ?? turno.minutosPorDefecto
    }

    var recordatoriosActivos: Bool {
        (defaults.object(forKey: Claves.recordatoriosActivos) as? Bool) ?? true
    }

    var segundoAvisoActivo: Bool {
        (defaults.object(forKey: Claves.segundoAviso) as? Bool) ?? true
    }
}
