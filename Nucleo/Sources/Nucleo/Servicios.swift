import Foundation

/// Traduce las respuestas de los servicios gratuitos a datos sencillos para la IA.
enum Servicios {
  static func objeto(_ datos: Data) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: datos)) as? [String: Any] ?? [:]
  }

  static func direccion(_ base: String, _ datos: [String: String]) -> URL? {
    var partes = URLComponents(string: base)
    partes?.queryItems = datos.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
    return partes?.url
  }

  // MARK: Tiempo (Open-Meteo)

  static func tiempo(_ datos: Data) throws -> [String: Any] {
    let raiz = objeto(datos)
    guard let ahora = raiz["current"] as? [String: Any], let dias = raiz["daily"] as? [String: Any],
      let fechas = dias["time"] as? [String]
    else { throw ErrorIA(mensaje: "No he podido consultar el tiempo.") }
    func dato(_ clave: String, _ indice: Int) -> Any { (dias[clave] as? [Any])?[seguro: indice] ?? "sin dato" }
    let previsiones: [[String: Any]] = fechas.enumerated().map { indice, fecha in
      [
        "fecha": fecha, "cielo": cielo(dato("weather_code", indice)), "maxima": dato("temperature_2m_max", indice),
        "minima": dato("temperature_2m_min", indice), "lluvia_por_ciento": dato("precipitation_probability_max", indice),
      ]
    }
    return [
      "ahora": [
        "grados": ahora["temperature_2m"] ?? "sin dato", "sensacion": ahora["apparent_temperature"] ?? "sin dato",
        "viento_kmh": ahora["wind_speed_10m"] ?? "sin dato", "cielo": cielo(ahora["weather_code"] ?? 0),
      ],
      "dias": previsiones,
    ]
  }

  private static func cielo(_ codigo: Any) -> String {
    switch (codigo as? NSNumber)?.intValue ?? -1 {
    case 0: return "despejado"
    case 1, 2: return "nubes y claros"
    case 3: return "nublado"
    case 45, 48: return "niebla"
    case 51...57: return "llovizna"
    case 61...67, 80...82: return "lluvia"
    case 71...77, 85, 86: return "nieve"
    case 95...99: return "tormenta"
    default: return "sin dato"
    }
  }

  // MARK: Productos (Open Food Facts)

  static func producto(_ datos: Data) throws -> [String: Any] {
    guard let producto = objeto(datos)["product"] as? [String: Any] else {
      throw ErrorIA(mensaje: "Ese producto no está en Open Food Facts.")
    }
    func primero(_ claves: String...) -> String? {
      claves.lazy.compactMap { producto[$0] as? String }.first { !$0.isEmpty }
    }
    var salida: [String: Any] = ["fuente": "Open Food Facts"]
    salida["nombre"] = primero("product_name_es", "product_name") ?? "sin nombre"
    salida["marca"] = primero("brands")
    salida["formato"] = primero("quantity")
    salida["ingredientes"] = primero("ingredients_text_es", "ingredients_text") ?? "no constan"
    salida["nutriscore"] = primero("nutriscore_grade")
    salida["alergenos"] = (producto["allergens_tags"] as? [String])?.map { $0.replacingOccurrences(of: "en:", with: "") }
    let nutrientes = producto["nutriments"] as? [String: Any] ?? [:]
    let nombres = [
      "energy-kcal_100g": "kcal", "proteins_100g": "proteinas_g", "carbohydrates_100g": "hidratos_g", "sugars_100g": "azucar_g",
      "fat_100g": "grasa_g", "saturated-fat_100g": "saturadas_g", "salt_100g": "sal_g", "fiber_100g": "fibra_g",
    ]
    var por100: [String: Any] = [:]
    for (clave, nombre) in nombres { por100[nombre] = nutrientes[clave] }
    salida["por_100_g"] = por100
    return salida
  }

  // MARK: Wikipedia

  static func wikipedia(_ datos: Data, letras: Int = 900) throws -> [[String: Any]] {
    let raiz = objeto(datos)
    if raiz["error"] != nil { throw ErrorIA(mensaje: "Wikipedia está saturada ahora mismo.") }
    let paginas = ((raiz["query"] as? [String: Any])?["pages"] as? [String: Any] ?? [:]).values
      .compactMap { $0 as? [String: Any] }
      .sorted { ($0["index"] as? Int ?? 0) < ($1["index"] as? Int ?? 0) }
    return paginas.map {
      ["titulo": $0["title"] ?? "", "texto": String(($0["extract"] as? String ?? "").prefix(letras)), "fuente": "Wikipedia"]
    }
  }

  // MARK: Medicamentos (CIMA, de la AEMPS)

  static let apartados: [String: (seccion: String, nombre: String)] = [
    "indicaciones": ("4.1", "Indicaciones"), "contraindicaciones": ("4.3", "Contraindicaciones"),
    "advertencias": ("4.4", "Advertencias"), "interacciones": ("4.5", "Interacciones"),
    "embarazo": ("4.6", "Embarazo y lactancia"), "conducir": ("4.7", "Conducción"),
    "reacciones_adversas": ("4.8", "Reacciones adversas"), "mecanismo": ("5.1", "Farmacodinamia"),
    "farmacocinetica": ("5.2", "Farmacocinética"), "excipientes": ("6.1", "Excipientes"),
    "conservacion": ("6.4", "Conservación"),
  ]

  /// Las cajas españolas llevan el código nacional dentro del código de barras: 847000 + 6 cifras + control.
  static func codigoNacional(de codigo: String) -> String? {
    let cifras = String(codigo.filter { $0.isASCII && $0.isNumber })
    if let prefijo = cifras.range(of: "847000") {
      let resto = cifras[prefijo.upperBound...]
      return resto.count >= 6 ? String(resto.prefix(6)) : nil
    }
    return cifras.count == 6 || cifras.count == 7 ? String(cifras.prefix(6)) : nil
  }

  /// Al buscar "ibuprofeno" salen antes las combinaciones. Se prefiere el que lleva solo eso.
  static func mejorMedicamento(_ lista: [[String: Any]], nombre: String) -> String? {
    let buscado = Intencion.normalizar(nombre)
    func puntos(_ ficha: [String: Any]) -> Int {
      let principio = Intencion.normalizar((ficha["vtm"] as? [String: Any])?["nombre"] as? String ?? "")
      let marca = Intencion.normalizar(ficha["nombre"] as? String ?? "")
      return (principio == buscado ? 2 : 0) + (marca.hasPrefix(buscado) ? 1 : 0)
    }
    let mejor = lista.enumerated().max { (puntos($0.element), -$0.offset) < (puntos($1.element), -$1.offset) }
    return mejor?.element["nregistro"] as? String
  }

  /// El resumen lo redacta el móvil con los datos oficiales, sin pasar por la IA.
  static func resumenMedicamento(_ ficha: [String: Any]) -> String {
    let nombre = (ficha["nombre"] as? String ?? "Medicamento").capitalized
    let principios = (ficha["principiosActivos"] as? [[String: Any]] ?? []).compactMap { principio -> String? in
      guard let nombre = principio["nombre"] as? String else { return nil }
      let dosis = [principio["cantidad"] as? String, principio["unidad"] as? String].compactMap { $0 }.joined(separator: " ")
      return "\(nombre.lowercased()) \(dosis)".trimmingCharacters(in: .whitespaces)
    }
    let grupo = (ficha["atcs"] as? [[String: Any]] ?? []).max { ($0["nivel"] as? Int ?? 0) < ($1["nivel"] as? Int ?? 0) }
    var frases = ["\(nombre)."]
    if !principios.isEmpty { frases.append("Principio activo: \(principios.joined(separator: ", ")).") }
    if let grupo, let codigo = grupo["codigo"] as? String, let texto = grupo["nombre"] as? String {
      frases.append("Código ATC \(codigo), \(texto.lowercased()).")
    }
    if let receta = ficha["cpresc"] as? String { frases.append("\(receta.capitalized(primera: true)).") }
    if ficha["conduc"] as? Bool == true { frases.append("Puede afectar a la conducción.") }
    if ficha["comerc"] as? Bool == false { frases.append("No está comercializado.") }
    if let laboratorio = ficha["labtitular"] as? String { frases.append("Laboratorio: \(laboratorio)") }
    return frases.joined(separator: " ")
  }

  static func apartado(_ datos: Data) -> String? {
    guard let lista = (try? JSONSerialization.jsonObject(with: datos)) as? [[String: Any]] else { return nil }
    let texto = lista.compactMap { ($0["contenido"] as? String).map { sinHTML($0) } }.joined(separator: "\n")
    return texto.isEmpty ? nil : texto
  }

  /// Se queda con los párrafos que mencionan lo que buscas, por ejemplo "alcohol" dentro de las interacciones.
  static func parrafos(_ texto: String, sobre buscado: String) -> String? {
    let raiz = Intencion.normalizar(buscado)
    guard !raiz.isEmpty else { return nil }
    let hallados = texto.components(separatedBy: "\n").filter { Intencion.normalizar($0).contains(raiz) }
    return hallados.isEmpty ? nil : hallados.joined(separator: "\n")
  }

  static func sinHTML(_ html: String) -> String {
    var texto = html.replacingOccurrences(of: #"[\r\n]+"#, with: " ", options: .regularExpression)
    texto = texto.replacingOccurrences(
      of: #"</(p|li|div|tr|h[1-6])>|<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
    texto = texto.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    let basicas = ["&nbsp;": " ", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&apos;": "'"]
    for (codigo, signo) in basicas { texto = texto.replacingOccurrences(of: codigo, with: signo) }
    texto = numericas(texto).replacingOccurrences(of: "&amp;", with: "&")
    return texto.components(separatedBy: "\n")
      .map { $0.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }.filter { !$0.isEmpty }
      .joined(separator: "\n")
  }

  /// Convierte "&#243;" y "&#xa0;" en su letra.
  private static func numericas(_ texto: String) -> String {
    var salida = ""
    var resto = texto[...]
    while let inicio = resto.range(of: "&#") {
      salida += resto[..<inicio.lowerBound]
      let detras = resto[inicio.upperBound...]
      guard let fin = detras.prefix(10).firstIndex(of: ";") else {
        salida += "&#"
        resto = detras
        continue
      }
      let codigo = detras[..<fin]
      let numero = codigo.lowercased().hasPrefix("x") ? UInt32(codigo.dropFirst(), radix: 16) : UInt32(codigo)
      if let numero, let letra = Unicode.Scalar(numero) { salida.unicodeScalars.append(letra) }
      resto = detras[detras.index(after: fin)...]
    }
    return salida + resto
  }
}

extension Array {
  subscript(seguro indice: Int) -> Element? { indices.contains(indice) ? self[indice] : nil }
}

extension String {
  func capitalized(primera: Bool) -> String { primera ? prefix(1).uppercased() + dropFirst().lowercased() : self }
}
