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

enum ModoRuta: String {
  case andando, coche, transporte, bici
}

/// Lo que puede devolver la IA: una frase para decir en alto o una orden de abrir una ruta.
enum RespuestaIA: Equatable {
  case hablar(String)
  case ruta(destino: String, modo: ModoRuta)
}

struct Turno: Equatable {
  let pregunta: String
  let respuesta: String
}

/// Prepara lo que se envía a Gemini e interpreta lo que devuelve.
enum Gemini {
  static func url(modelo: ModeloGemini) -> URL {
    URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(modelo.rawValue):generateContent")!
  }

  static func instrucciones(perfil: String) -> String {
    var texto = """
      Eres un asistente que habla al oído de una persona que lleva gafas con cámara. \
      La foto es lo que está mirando ahora mismo.
      Responde en el idioma de la pregunta, normalmente español de España. Una a tres frases cortas, \
      sin listas, sin símbolos y sin preámbulos, porque la respuesta se lee en voz alta.
      Da primero la respuesta directa. Si te pide elegir, elige una opción y di por qué en una frase.
      No inventes precios, textos ni marcas: usa solo lo que se lea en la foto. Si no se lee bien, \
      dilo y pide que se acerque.
      Si te pide leer o traducir algo, puedes alargarte lo necesario.
      Con medicamentos, limítate a leer lo que pone el envase y remite al prospecto o a un farmacéutico \
      para dosis y uso.
      No identifiques a personas por su cara.
      Si quiere ir a un sitio, usa la función abrir_ruta.
      """
    let limpio = perfil.trimmingCharacters(in: .whitespacesAndNewlines)
    if !limpio.isEmpty {
      texto += "\nLo que la persona te ha contado de sí misma (úsalo solo si viene al caso): \(limpio)"
    }
    return texto
  }

  static func cuerpo(pregunta: String, jpeg: Data?, perfil: String, historial: [Turno]) throws -> Data {
    var contenidos: [[String: Any]] = []
    for turno in historial {
      contenidos.append(["role": "user", "parts": [["text": turno.pregunta]]])
      contenidos.append(["role": "model", "parts": [["text": turno.respuesta]]])
    }
    var partes: [[String: Any]] = []
    if let jpeg {
      partes.append(["inline_data": ["mime_type": "image/jpeg", "data": jpeg.base64EncodedString()]])
    }
    partes.append(["text": pregunta])
    contenidos.append(["role": "user", "parts": partes])

    let abrirRuta: [String: Any] = [
      "name": "abrir_ruta",
      "description": "Abre el mapa del móvil con la ruta hasta un sitio, con indicaciones por voz.",
      "parameters": [
        "type": "object",
        "properties": [
          "destino": ["type": "string", "description": "Nombre o dirección del sitio, lo más completo posible"],
          "modo": ["type": "string", "enum": ["andando", "coche", "transporte", "bici"]],
        ],
        "required": ["destino"],
      ] as [String: Any],
    ]
    let raiz: [String: Any] = [
      "system_instruction": ["parts": [["text": instrucciones(perfil: perfil)]]],
      "contents": contenidos,
      "tools": [["function_declarations": [abrirRuta]]],
      "generationConfig": ["maxOutputTokens": 4096],
    ]
    return try JSONSerialization.data(withJSONObject: raiz)
  }

  static func interpretar(estado: Int, datos: Data) throws -> RespuestaIA {
    let raiz = (try? JSONSerialization.jsonObject(with: datos)) as? [String: Any] ?? [:]
    guard estado == 200 else { throw error(estado: estado, raiz: raiz) }

    let candidato = (raiz["candidates"] as? [[String: Any]])?.first
    let partes = (candidato?["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []

    for parte in partes {
      guard let llamada = parte["functionCall"] as? [String: Any],
        llamada["name"] as? String == "abrir_ruta",
        let argumentos = llamada["args"] as? [String: Any],
        let destino = argumentos["destino"] as? String, !destino.isEmpty
      else { continue }
      let modo = (argumentos["modo"] as? String).flatMap { ModoRuta(rawValue: $0) } ?? .andando
      return .ruta(destino: destino, modo: modo)
    }

    // Las partes marcadas como "thought" son razonamiento interno, no la respuesta.
    let texto = partes.filter { $0["thought"] as? Bool != true }.compactMap { $0["text"] as? String }.joined()
    let limpio = Intencion.limpiarParaVoz(texto)
    guard !limpio.isEmpty else {
      throw ErrorIA(mensaje: "La IA no ha dado respuesta. Prueba a preguntarlo de otra forma.")
    }
    return .hablar(limpio)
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
      return ErrorIA(mensaje: "Gemini ha dado un error \(estado). \(detalle)")
    }
  }
}

/// Construye la dirección que abre Google Maps o Mapas de Apple.
enum Rutas {
  static func url(destino: String, modo: ModoRuta, google: Bool) -> URL? {
    var partes = URLComponents()
    partes.scheme = "https"
    if google {
      partes.host = "www.google.com"
      partes.path = "/maps/dir/"
      let viaje: String
      switch modo {
      case .andando: viaje = "walking"
      case .coche: viaje = "driving"
      case .transporte: viaje = "transit"
      case .bici: viaje = "bicycling"
      }
      partes.queryItems = [
        URLQueryItem(name: "api", value: "1"),
        URLQueryItem(name: "destination", value: destino),
        URLQueryItem(name: "travelmode", value: viaje),
        // Pide empezar a guiar directamente, sin quedarse en el resumen de la ruta.
        URLQueryItem(name: "dir_action", value: "navigate"),
      ]
    } else {
      partes.host = "maps.apple.com"
      partes.path = "/"
      let viaje: String
      switch modo {
      case .andando: viaje = "w"
      case .coche: viaje = "d"
      case .transporte: viaje = "r"
      case .bici: viaje = "b"
      }
      partes.queryItems = [
        URLQueryItem(name: "daddr", value: destino),
        URLQueryItem(name: "dirflg", value: viaje),
      ]
    }
    return partes.url
  }
}
