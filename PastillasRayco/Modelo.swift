import Foundation

// MARK: - Medicación y turnos

enum Medicamento: String, CaseIterable, Codable, Hashable {
    case vetmedin, terbasmin, cardalis, libeo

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
struct Toma: Identifiable, Equatable {
    let fecha: String          // yyyy-MM-dd
    let turno: Turno
    let medicamento: Medicamento
    let dadoPor: String
    let hora: Date

    var id: String { Toma.clave(fecha: fecha, turno: turno, medicamento: medicamento) }

    static func clave(fecha: String, turno: Turno, medicamento: Medicamento) -> String {
        "\(fecha)_\(turno.rawValue)_\(medicamento.rawValue)"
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

    static var guardado: Grupo? {
        UserDefaults.standard.string(forKey: "grupo").flatMap { Grupo(codigo: $0) }
    }
}

// MARK: - Fechas

enum Fechas {
    static let formatoClave: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static let formatoHora: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "HH:mm"
        return f
    }()

    static let formatoDia: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "EEEE d 'de' MMMM"
        return f
    }()

    static func clave(de fecha: Date) -> String { formatoClave.string(from: fecha) }

    static var hoy: String { clave(de: Date()) }

    static func fecha(deClave clave: String) -> Date? { formatoClave.date(from: clave) }

    /// Claves de los últimos `n` días, empezando por hoy.
    static func ultimosDias(_ n: Int) -> [String] {
        let cal = Calendar.current
        return (0..<n).compactMap { offset in
            cal.date(byAdding: .day, value: -offset, to: Date()).map { clave(de: $0) }
        }
    }

    static func hora(_ fecha: Date) -> String { formatoHora.string(from: fecha) }

    static func diaLegible(_ clave: String) -> String {
        if clave == hoy { return "Hoy" }
        if let ayer = Calendar.current.date(byAdding: .day, value: -1, to: Date()), clave == self.clave(de: ayer) {
            return "Ayer"
        }
        guard let f = fecha(deClave: clave) else { return clave }
        return formatoDia.string(from: f).capitalized(with: Locale(identifier: "es_ES"))
    }

    /// Fecha en formato RFC 3339 para Firestore.
    static func aISO(_ fecha: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: fecha)
    }

    /// Firestore devuelve hasta nanosegundos; se descartan los decimales antes de leerla.
    static func desdeISO(_ texto: String) -> Date? {
        let sinDecimales = texto.replacingOccurrences(of: "\\.[0-9]+", with: "", options: .regularExpression)
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: sinDecimales)
    }

    static func textoMinutos(_ minutos: Int) -> String {
        String(format: "%02d:%02d", minutos / 60, minutos % 60)
    }
}

// MARK: - Ajustes locales (no se sincronizan)

enum Ajustes {
    static var defaults: UserDefaults { .standard }

    static func minutos(_ turno: Turno) -> Int {
        (defaults.object(forKey: turno.claveHora) as? Int) ?? turno.minutosPorDefecto
    }

    static var recordatoriosActivos: Bool {
        (defaults.object(forKey: "recordatoriosActivos") as? Bool) ?? true
    }

    static var segundoAvisoActivo: Bool {
        (defaults.object(forKey: "segundoAviso") as? Bool) ?? true
    }
}
