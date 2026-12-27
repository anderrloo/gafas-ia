import Foundation

/// Órdenes que se resuelven en el móvil, sin gastar una pregunta de Gemini.
enum OrdenLocal: Equatable {
  case repetir, masDespacio, masRapido, parar, adios
}

/// Entiende lo básico de una frase antes de llamar a la IA.
enum Intencion {
  /// Quita tildes, mayúsculas y signos para comparar "¿Cómo?" con "como".
  static func normalizar(_ texto: String) -> String {
    let plano = texto.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
      .lowercased()
    return plano.map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined()
      .split(separator: " ").joined(separator: " ")
  }

  private static let palabrasDeMirar: Set<String> = [
    "esto", "este", "esta", "estos", "estas", "eso", "ese", "esa", "aqui", "ahi", "ves", "veo", "mira", "mirando",
    "lee", "leeme", "leemelo", "leelo", "traduce", "traducelo", "compro", "foto", "escanea", "escanealo", "cartel",
    "etiqueta", "delante", "pone", "describe", "identifica",
  ]
  private static let tiempoNoVista = [
    "esta noche", "esta tarde", "esta manana", "esta semana", "este mes", "este finde", "este fin", "este ano",
    "este lunes", "este martes", "este miercoles", "este jueves", "este viernes", "este sabado", "este domingo",
    "por aqui", "aqui cerca", "cerca de aqui",
  ]

  /// Decide si conviene sacar la foto antes de preguntar. Si aquí sale que no y la IA
  /// necesita ver algo, puede pedir la foto ella misma con la herramienta "mirar".
  static func necesitaFoto(_ pregunta: String) -> Bool {
    // "está" (del verbo estar) no señala nada; "esta" (demostrativo) sí.
    let sinVerbo = pregunta.lowercased().replacingOccurrences(of: "está", with: " ")
    var texto = " " + normalizar(sinVerbo) + " "
    for frase in tiempoNoVista { texto = texto.replacingOccurrences(of: " \(frase) ", with: " ") }
    return texto.split(separator: " ").contains { palabrasDeMirar.contains(String($0)) }
  }

  static func ordenLocal(_ frase: String) -> OrdenLocal? {
    switch normalizar(frase) {
    case "repite", "repitelo", "repitemelo", "otra vez", "que has dicho", "como has dicho": return .repetir
    case "mas despacio", "habla mas despacio", "mas lento": return .masDespacio
    case "mas rapido", "habla mas rapido", "mas deprisa": return .masRapido
    case "para", "parate", "calla", "callate", "silencio", "stop": return .parar
    case "adios", "hasta luego", "ya esta", "nada mas", "eso es todo", "gracias adios", "termina": return .adios
    default: return nil
    }
  }

  /// Busca la palabra de activación y devuelve lo que se ha dicho después.
  /// "vale oye gafas qué hora es" con "oye gafas" devuelve "qué hora es".
  static func despuesDe(_ clave: String, en texto: String) -> String? {
    let buscadas = normalizar(clave).split(separator: " ").map(String.init)
    guard !buscadas.isEmpty else { return nil }
    let originales = texto.split(separator: " ").map(String.init)
    let palabras = originales.map { normalizar($0) }
    guard palabras.count >= buscadas.count else { return nil }
    for inicio in (0...(palabras.count - buscadas.count)).reversed()
    where Array(palabras[inicio..<(inicio + buscadas.count)]) == buscadas {
      return originales[(inicio + buscadas.count)...].joined(separator: " ")
    }
    return nil
  }

  /// La voz leería los asteriscos y almohadillas en alto, así que se quitan.
  static func limpiarParaVoz(_ texto: String) -> String {
    var limpio = texto
    for signo in ["**", "__", "`", "#", "*"] { limpio = limpio.replacingOccurrences(of: signo, with: "") }
    return limpio.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

/// Un trozo de la respuesta y el idioma en el que hay que leerlo.
struct TrozoDeVoz: Equatable {
  let idioma: String
  let texto: String
}

/// La IA marca lo que va en otro idioma así: [[it:buongiorno]]. Con eso cada trozo se lee con su voz.
enum Pronunciacion {
  static func trozos(_ texto: String, porDefecto: String = "es") -> [TrozoDeVoz] {
    var salida: [TrozoDeVoz] = []
    func anadir(_ idioma: String, _ trozo: Substring) {
      let limpio = trozo.trimmingCharacters(in: .whitespacesAndNewlines)
      // Un punto suelto entre dos idiomas no se lee.
      if limpio.contains(where: { $0.isLetter || $0.isNumber }) {
        salida.append(TrozoDeVoz(idioma: idioma, texto: limpio))
      }
    }
    var resto = texto[...]
    while let abre = resto.range(of: "[["), let cierra = resto.range(of: "]]", range: abre.upperBound..<resto.endIndex) {
      anadir(porDefecto, resto[..<abre.lowerBound])
      let dentro = resto[abre.upperBound..<cierra.lowerBound]
      if let dosPuntos = dentro.firstIndex(of: ":"), dentro.distance(from: dentro.startIndex, to: dosPuntos) == 2 {
        anadir(String(dentro[..<dosPuntos]).lowercased(), dentro[dentro.index(after: dosPuntos)...])
      } else {
        anadir(porDefecto, dentro)
      }
      resto = resto[cierra.upperBound...]
    }
    anadir(porDefecto, resto)
    return salida
  }

  /// El mismo texto sin las marcas, para enseñarlo en pantalla.
  static func paraPantalla(_ texto: String) -> String {
    texto.replacingOccurrences(of: #"\[\[(?:[A-Za-z]{2}:)?(.*?)\]\]"#, with: "$1", options: .regularExpression)
  }
}
