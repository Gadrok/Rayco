import Foundation

/// Un cambio hecho en este iPhone que todavía no consta en Firestore.
struct Operacion: Codable, Equatable, Identifiable {
    enum Tipo: Codable, Equatable {
        case poner(Toma)
        /// `actualizada`: marca de tiempo de la toma que se quería borrar, si se conocía.
        case quitar(clave: String, actualizada: String?)
    }

    let id: UUID
    let tipo: Tipo

    init(_ tipo: Tipo, id: UUID = UUID()) {
        self.id = id
        self.tipo = tipo
    }

    var clave: String {
        switch tipo {
        case .poner(let t): return t.id
        case .quitar(let c, _): return c
        }
    }
}

/// Copia local de las tomas: lo último que se leyó de Firestore más los cambios propios pendientes de enviar.
/// Se guarda en el iPhone, así que la app muestra el último estado conocido aunque no haya conexión.
struct Registro: Codable, Equatable {
    /// Último estado conocido del servidor.
    var remotas: [String: Toma] = [:]
    /// Cambios de este iPhone, en orden, que aún no se han enviado.
    var pendientes: [Operacion] = []

    /// Lo que se ve en pantalla: el servidor con los cambios pendientes aplicados encima.
    var visibles: [String: Toma] {
        var r = remotas
        for op in pendientes {
            switch op.tipo {
            case .poner(let t): r[t.id] = t
            case .quitar(let c, _): r[c] = nil
            }
        }
        return r
    }

    func pendiente(_ clave: String) -> Bool {
        pendientes.contains { $0.clave == clave }
    }

    /// Añade las tomas que aún no constan. Devuelve las añadidas.
    /// `enviando`: operación que está en camino y no se puede retirar.
    @discardableResult
    mutating func poner(_ tomas: [Toma], enviando: UUID? = nil) -> [Toma] {
        let actuales = visibles
        let nuevas = tomas.filter { actuales[$0.id] == nil }
        for t in nuevas {
            // Si había un "quitar" sin enviar y el servidor aún la tiene, basta con anularlo.
            if let i = pendientes.lastIndex(where: { $0.clave == t.id }),
               pendientes[i].id != enviando,
               case .quitar = pendientes[i].tipo,
               remotas[t.id] != nil {
                pendientes.remove(at: i)
            } else {
                pendientes.append(Operacion(.poner(t)))
            }
        }
        return nuevas
    }

    /// Quita una toma. Devuelve false si no constaba.
    @discardableResult
    mutating func quitar(_ clave: String, enviando: UUID? = nil) -> Bool {
        guard visibles[clave] != nil else { return false }
        // Si era una toma propia que aún no se había enviado, basta con retirarla de la cola.
        if let i = pendientes.lastIndex(where: { $0.clave == clave }),
           pendientes[i].id != enviando,
           case .poner = pendientes[i].tipo,
           remotas[clave] == nil {
            pendientes.remove(at: i)
        } else {
            pendientes.append(Operacion(.quitar(clave: clave, actualizada: remotas[clave]?.actualizada)))
        }
        return true
    }

    /// Sustituye las tomas del servidor desde `fecha` en adelante por las recibidas.
    mutating func aplicarLectura(_ recibidas: [Toma], desde fecha: String) {
        var nuevas = remotas.filter { $0.value.fecha < fecha }
        for t in recibidas where t.fecha >= fecha { nuevas[t.id] = t }
        remotas = nuevas
    }

    /// Olvida las tomas anteriores a `fecha` (no afecta a los cambios pendientes).
    mutating func podar(antesDe fecha: String) {
        remotas = remotas.filter { $0.value.fecha >= fecha }
    }

    /// Aplica la respuesta del servidor a una operación enviada y la retira de la cola.
    mutating func confirmar(_ op: Operacion, resultado: ResultadoEscritura) {
        pendientes.removeAll { $0.id == op.id }
        switch (op.tipo, resultado) {
        case let (.poner(t), .hecho(actualizada)):
            var guardada = t
            guardada.actualizada = actualizada
            remotas[t.id] = guardada
        case let (.poner(t), .conflicto):
            // La otra persona ya la había registrado. Hasta leer la suya, se sigue mostrando como dada.
            if remotas[t.id] == nil { remotas[t.id] = t }
        case let (.quitar(clave, _), .hecho):
            remotas[clave] = nil
        case (.quitar, .conflicto):
            // La toma ha cambiado en el servidor (alguien la ha vuelto a marcar): se respeta.
            break
        }
    }

    /// Retira una operación que el servidor rechaza siempre.
    mutating func descartar(_ op: Operacion) {
        pendientes.removeAll { $0.id == op.id }
    }
}
