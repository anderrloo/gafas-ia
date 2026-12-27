import Foundation

/// Los cajones donde se guarda todo lo que le pides que recuerde.
enum Coleccion: String, Codable, CaseIterable, Identifiable {
  case notas, compra, carrito, precios, despensa, menus, gastos, garantias, aparcamiento, objetos, tarjetas, resultados,
    series, entrenos, habitos, diario, viajes, restaurantes, ideas, salir, conversaciones

  var id: String { rawValue }
  var nombre: String {
    switch self {
    case .notas: return "Notas"
    case .compra: return "Lista de la compra"
    case .carrito: return "Carrito de hoy"
    case .precios: return "Precios"
    case .despensa: return "Despensa e inventario"
    case .menus: return "Menús y recetas"
    case .gastos: return "Gastos"
    case .garantias: return "Garantías y tickets"
    case .aparcamiento: return "Aparcamiento"
    case .objetos: return "Dónde he dejado"
    case .tarjetas: return "Tarjetas de estudio"
    case .resultados: return "Resultados de test"
    case .series: return "Series del gimnasio"
    case .entrenos: return "Entrenos planificados"
    case .habitos: return "Hábitos"
    case .diario: return "Diario"
    case .viajes: return "Viajes"
    case .restaurantes: return "Restaurantes (agencia)"
    case .ideas: return "Ideas"
    case .salir: return "Antes de salir de casa"
    case .conversaciones: return "Lo que has preguntado"
    }
  }
  var icono: String {
    switch self {
    case .notas: return "note.text"
    case .compra: return "cart"
    case .carrito: return "basket"
    case .precios: return "tag"
    case .despensa: return "cabinet"
    case .menus: return "fork.knife"
    case .gastos: return "eurosign.circle"
    case .garantias: return "doc.text"
    case .aparcamiento: return "car"
    case .objetos: return "key"
    case .tarjetas: return "rectangle.on.rectangle"
    case .resultados: return "chart.bar"
    case .series: return "dumbbell"
    case .entrenos: return "figure.run"
    case .habitos: return "checkmark.circle"
    case .diario: return "book"
    case .viajes: return "airplane"
    case .restaurantes: return "building.2"
    case .ideas: return "lightbulb"
    case .salir: return "door.left.hand.open"
    case .conversaciones: return "bubble.left.and.bubble.right"
    }
  }
}

struct Registro: Codable, Identifiable, Equatable {
  var id = String(UUID().uuidString.prefix(8)).lowercased()
  var coleccion: Coleccion
  var titulo: String
  var detalle: String?
  var cantidad: Double?
  var unidad: String?
  var importe: Double?
  var asignatura: String?
  var fecha = Date()
  var vence: Date?
  var latitud: Double?
  var longitud: Double?
  var foto: String?
  var hecho = false
  var repaso: Repaso?

  /// Lo que se le cuenta a la IA. Sin campos vacíos, para gastar menos.
  func resumen() -> [String: Any] {
    var datos: [String: Any] = [
      "id": id, "coleccion": coleccion.rawValue, "titulo": titulo, "fecha": Fechas.texto(fecha),
    ]
    if let detalle { datos["detalle"] = String(detalle.prefix(600)) }
    if let cantidad { datos["cantidad"] = cantidad }
    if let unidad { datos["unidad"] = unidad }
    if let importe { datos["importe"] = importe }
    if let asignatura { datos["asignatura"] = asignatura }
    if let vence { datos["vence"] = Fechas.texto(vence) }
    if let latitud, let longitud { datos["coordenadas"] = "\(latitud),\(longitud)" }
    if foto != nil { datos["tiene_foto"] = true }
    if hecho { datos["hecho"] = true }
    return datos
  }
}

enum Busqueda {
  /// Busca por palabras sueltas, sin tildes, y ordena por las que más coinciden y luego lo más reciente.
  static func filtrar(
    _ todos: [Registro], coleccion: Coleccion? = nil, texto: String? = nil, desde: Date? = nil, hasta: Date? = nil,
    limite: Int = 20
  ) -> [Registro] {
    let vacias: Set<String> = ["el", "la", "los", "las", "de", "del", "un", "una", "que", "en", "y", "a", "mi", "mis"]
    let palabras = Intencion.normalizar(texto ?? "").split(separator: " ").map(String.init).filter { !vacias.contains($0) }
    let candidatos = todos.filter { registro in
      if let coleccion { if registro.coleccion != coleccion { return false } }
      if let desde, registro.fecha < desde { return false }
      if let hasta, registro.fecha > hasta { return false }
      return true
    }
    let puntuados = candidatos.compactMap { registro -> (Registro, Int)? in
      guard !palabras.isEmpty else { return (registro, 0) }
      let contenido = Intencion.normalizar(
        [registro.titulo, registro.detalle ?? "", registro.asignatura ?? ""].joined(separator: " "))
      // Con la raíz basta: "yogures" encuentra "yogur".
      let aciertos = palabras.filter { contenido.contains($0.count > 5 ? String($0.dropLast(2)) : $0) }.count
      return aciertos > 0 ? (registro, aciertos) : nil
    }
    return puntuados.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.fecha > $1.0.fecha }.prefix(limite).map(\.0)
  }

  static func sumar(_ registros: [Registro], importe: Bool, agrupar: String?) -> [String: Any] {
    func valor(_ registro: Registro) -> Double {
      importe ? (registro.importe ?? 0) * (registro.coleccion == .carrito ? registro.cantidad ?? 1 : 1) : registro.cantidad ?? 0
    }
    var datos: [String: Any] = [
      "total": redondear(registros.reduce(0) { $0 + valor($1) }), "registros": registros.count,
    ]
    if let agrupar {
      let grupos = Dictionary(grouping: registros) { registro -> String in
        switch agrupar {
        case "mes": return String(Fechas.texto(registro.fecha).prefix(7))
        case "asignatura": return registro.asignatura ?? "sin asignatura"
        default: return Intencion.normalizar(registro.titulo)
        }
      }
      datos["grupos"] = grupos.mapValues { redondear($0.reduce(0) { $0 + valor($1) }) }
    }
    return datos
  }

  private static func redondear(_ numero: Double) -> Double { (numero * 100).rounded() / 100 }
}

/// Repaso espaciado: lo que aciertas tarda más en volver a salir y lo que fallas vuelve enseguida.
/// Es una versión sencilla del método SM-2, el que popularizó Anki.
struct Repaso: Codable, Equatable {
  var facilidad = 2.5
  var dias = 0.0
  var aciertos = 0
  var proxima = Date.distantPast

  /// Nota de 0 (ni idea) a 5 (perfecto).
  func tras(nota: Int, ahora: Date = Date()) -> Repaso {
    var nuevo = self
    let nota = min(5, max(0, nota))
    if nota < 3 {
      nuevo.aciertos = 0
      nuevo.dias = 0
      nuevo.proxima = ahora.addingTimeInterval(10 * 60)
    } else {
      nuevo.aciertos += 1
      nuevo.dias = nuevo.aciertos == 1 ? 1 : nuevo.aciertos == 2 ? 4 : (dias * facilidad).rounded()
      nuevo.proxima = ahora.addingTimeInterval(nuevo.dias * 86400)
    }
    let distancia = Double(5 - nota)
    nuevo.facilidad = max(1.3, facilidad + 0.1 - distancia * (0.08 + distancia * 0.02))
    return nuevo
  }

  static func siguiente(_ registros: [Registro], asignatura: String?, ahora: Date = Date()) -> (Registro?, pendientes: Int) {
    let buscada = asignatura.map { Intencion.normalizar($0) }
    let tocan = registros.filter { registro in
      guard registro.coleccion == .tarjetas, (registro.repaso?.proxima ?? .distantPast) <= ahora else { return false }
      guard let buscada else { return true }
      return Intencion.normalizar(registro.asignatura ?? "").contains(buscada)
    }
    let elegida = tocan.min { ($0.repaso?.proxima ?? .distantPast, $0.fecha) < ($1.repaso?.proxima ?? .distantPast, $1.fecha) }
    return (elegida, tocan.count)
  }

  /// Archivo que Anki sabe importar: pregunta, respuesta y etiqueta separadas por tabuladores.
  static func paraAnki(_ registros: [Registro]) -> String {
    func limpio(_ texto: String) -> String {
      texto.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\"", with: "\"\"")
    }
    let filas = registros.filter { $0.coleccion == .tarjetas }.map {
      let etiqueta = ($0.asignatura ?? "gafas").replacingOccurrences(of: " ", with: "_")
      return "\"\(limpio($0.titulo))\"\t\"\(limpio($0.detalle ?? ""))\"\t\(limpio(etiqueta))"
    }
    return (["#separator:tab", "#html:false", "#tags column:3"] + filas).joined(separator: "\n") + "\n"
  }
}

enum Fechas {
  private static func formato(_ patron: String) -> DateFormatter {
    let formato = DateFormatter()
    formato.locale = Locale(identifier: "en_US_POSIX")
    formato.timeZone = .current
    formato.dateFormat = patron
    return formato
  }

  static func texto(_ fecha: Date) -> String { formato("yyyy-MM-dd'T'HH:mm").string(from: fecha) }

  static func leer(_ texto: String?) -> Date? {
    guard let texto else { return nil }
    for patron in ["yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
      if let fecha = formato(patron).date(from: texto) { return fecha }
    }
    return ISO8601DateFormatter().date(from: texto)
  }

  /// "domingo, 27 de diciembre de 2026, 17:20"
  static func hablada(_ fecha: Date) -> String {
    let formato = DateFormatter()
    formato.locale = Locale(identifier: "es_ES")
    formato.dateFormat = "EEEE, d 'de' MMMM 'de' yyyy, HH:mm"
    return formato.string(from: fecha)
  }
}
