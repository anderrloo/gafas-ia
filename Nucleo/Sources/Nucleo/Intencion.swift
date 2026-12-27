import Foundation

/// Decide, antes de llamar a la IA, si hace falta sacar una foto.
/// Pedir una ruta no la necesita, y ahorrarla gasta menos batería y responde antes.
enum Intencion {
  private static let frasesDeRuta = [
    "llevame a", "llevame al", "como llego", "como voy a", "como ir a", "ruta a", "ruta hasta",
    "guiame", "indicaciones para", "indicaciones hasta", "navega a", "navega hasta",
  ]
  private static let mencionaLoQueVe = [
    "esta direccion", "este sitio", "esta calle", "este lugar", "este cartel", "aqui pone", "lo que pone",
  ]

  static func necesitaFoto(_ pregunta: String) -> Bool {
    let texto = normalizar(pregunta)
    let esRuta = frasesDeRuta.contains { texto.contains($0) }
    let senalaAlgo = mencionaLoQueVe.contains { texto.contains($0) }
    return !esRuta || senalaAlgo
  }

  /// Quita tildes y mayúsculas para comparar "Cómo" con "como".
  static func normalizar(_ texto: String) -> String {
    texto.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES")).lowercased()
  }

  /// La voz leería los asteriscos y almohadillas en alto, así que se quitan.
  static func limpiarParaVoz(_ texto: String) -> String {
    var limpio = texto
    for signo in ["**", "__", "`", "#", "*"] { limpio = limpio.replacingOccurrences(of: signo, with: "") }
    return limpio.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
