import Foundation

struct ErrorIA: LocalizedError, Equatable {
  let mensaje: String
  var errorDescription: String? { mensaje }
}

enum ModeloGemini: String, CaseIterable, Identifiable {
  case rapido = "gemini-3.5-flash-lite"
  case listo = "gemini-3.8-flash"

  var id: String { rawValue }
  var nombre: String {
    switch self {
    case .rapido: return "Rápido (más preguntas al día)"
    case .listo: return "Más listo (pocas al día)"
    }
  }
}

struct Turno: Equatable {
  let pregunta: String
  let respuesta: String
}

/// Una orden de la IA: "usa esta herramienta con estos datos".
struct Llamada {
  let id: String?
  let nombre: String
  let datos: [String: Any]

  func texto(_ clave: String) -> String? {
    guard let valor = datos[clave] as? String else { return nil }
    let limpio = valor.trimmingCharacters(in: .whitespacesAndNewlines)
    return limpio.isEmpty ? nil : limpio
  }
  /// La IA a veces manda los números como texto ("2,50").
  func numero(_ clave: String) -> Double? {
    if let numero = datos[clave] as? NSNumber { return numero.doubleValue }
    return texto(clave).flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) }
  }
  func siNo(_ clave: String) -> Bool? {
    if let valor = datos[clave] as? Bool { return valor }
    return texto(clave).map { ["true", "si", "sí"].contains($0.lowercased()) }
  }
  func lista(_ clave: String) -> [String] {
    datos[clave] as? [String] ?? texto(clave).map { [$0] } ?? []
  }
}

struct RespuestaModelo {
  /// Se devuelve tal cual en la siguiente vuelta: lleva firmas que Gemini comprueba.
  let crudo: [String: Any]
  let texto: String
  let llamadas: [Llamada]
}

/// Prepara lo que se envía a Gemini e interpreta lo que devuelve.
enum Gemini {
  static func url(modelo: ModeloGemini) -> URL {
    URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(modelo.rawValue):generateContent")!
  }

  static func mensaje(_ texto: String, fotos: [Data] = []) -> [String: Any] {
    var partes: [[String: Any]] = fotos.map {
      ["inlineData": ["mimeType": "image/jpeg", "data": $0.base64EncodedString()]]
    }
    partes.append(["text": texto])
    return ["role": "user", "parts": partes]
  }

  static func historial(_ turnos: [Turno]) -> [[String: Any]] {
    turnos.flatMap { turno in
      [
        ["role": "user", "parts": [["text": turno.pregunta]]],
        ["role": "model", "parts": [["text": turno.respuesta]]],
      ] as [[String: Any]]
    }
  }

  /// Contesta a la IA con lo que han devuelto las herramientas, en el mismo orden en que las pidió.
  static func resultados(_ pares: [(Llamada, [String: Any])]) -> [String: Any] {
    let partes: [[String: Any]] = pares.map { llamada, datos in
      var respuesta: [String: Any] = ["name": llamada.nombre, "response": datos]
      if let id = llamada.id { respuesta["id"] = id }
      return ["functionResponse": respuesta]
    }
    return ["role": "user", "parts": partes]
  }

  static func cuerpo(
    instrucciones: String, contenidos: [[String: Any]], herramientas: [[String: Any]] = []
  ) throws -> Data {
    var raiz: [String: Any] = [
      "systemInstruction": ["parts": [["text": instrucciones]]],
      "contents": contenidos,
      "generationConfig": ["maxOutputTokens": 8192],
    ]
    if !herramientas.isEmpty { raiz["tools"] = [["functionDeclarations": herramientas]] }
    return try JSONSerialization.data(withJSONObject: raiz)
  }

  static func interpretar(estado: Int, datos: Data) throws -> RespuestaModelo {
    let raiz = (try? JSONSerialization.jsonObject(with: datos)) as? [String: Any] ?? [:]
    guard estado == 200 else { throw error(estado: estado, raiz: raiz) }

    let contenido = (raiz["candidates"] as? [[String: Any]])?.first?["content"] as? [String: Any] ?? [:]
    let partes = contenido["parts"] as? [[String: Any]] ?? []
    let llamadas = partes.compactMap { parte -> Llamada? in
      guard let orden = parte["functionCall"] as? [String: Any], let nombre = orden["name"] as? String else { return nil }
      return Llamada(id: orden["id"] as? String, nombre: nombre, datos: orden["args"] as? [String: Any] ?? [:])
    }
    // Las partes marcadas como "thought" son razonamiento interno, no la respuesta.
    let texto = partes.filter { $0["thought"] as? Bool != true }.compactMap { $0["text"] as? String }.joined()
    let limpio = Intencion.limpiarParaVoz(texto)
    guard !limpio.isEmpty || !llamadas.isEmpty else {
      throw ErrorIA(mensaje: "La IA no ha dado respuesta. Prueba a preguntarlo de otra forma.")
    }
    return RespuestaModelo(crudo: contenido, texto: limpio, llamadas: llamadas)
  }

  private static func error(estado: Int, raiz: [String: Any]) -> ErrorIA {
    let detalle = (raiz["error"] as? [String: Any])?["message"] as? String ?? ""
    switch estado {
    case 429:
      return ErrorIA(mensaje: "Has llegado al tope gratis de Gemini. Espera un poco o cambia de modelo en Ajustes.")
    case 401, 403:
      return ErrorIA(mensaje: "Gemini no acepta la clave. Revísala en Ajustes.")
    case 400 where detalle.localizedCaseInsensitiveContains("api key"):
      return ErrorIA(mensaje: "La clave de Gemini no es válida. Revísala en Ajustes.")
    case 500...:
      return ErrorIA(mensaje: "Gemini está saturado ahora mismo. Prueba en un momento.")
    default:
      return ErrorIA(mensaje: "Gemini ha dado un error \(estado). \(detalle.prefix(200))")
    }
  }
}
