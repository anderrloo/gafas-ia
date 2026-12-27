import Foundation

enum ModoRuta: String {
  case andando, coche, transporte, bici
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
