import CoreLocation
import MapKit

/// Dónde estás y qué hay alrededor.
@MainActor
final class Lugares {
  private let gestor = CLLocationManager()
  private let oyente = OyenteDeUbicacion()

  init() {
    gestor.delegate = oyente
    gestor.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
  }

  func aqui() async throws -> CLLocation {
    if gestor.authorizationStatus == .notDetermined {
      gestor.requestWhenInUseAuthorization()
      _ = try await esperar(segundos: 30) { self.gestor.authorizationStatus != .notDetermined }
    }
    guard [.authorizedWhenInUse, .authorizedAlways].contains(gestor.authorizationStatus) else {
      throw ErrorIA(mensaje: "Falta el permiso de ubicación. Actívalo en los Ajustes del iPhone, en Gafas IA.")
    }
    // Una posición de hace menos de un minuto sirve y ahorra esperar al GPS.
    if let reciente = gestor.location, reciente.timestamp.timeIntervalSinceNow > -60, reciente.horizontalAccuracy < 60 {
      return reciente
    }
    oyente.posicion.valor = nil
    oyente.fallo.valor = nil
    gestor.requestLocation()
    _ = try await esperar(segundos: 12) { self.oyente.posicion.valor != nil || self.oyente.fallo.valor == true }
    guard let posicion = oyente.posicion.valor ?? gestor.location else {
      throw ErrorIA(mensaje: "No consigo saber dónde estás.")
    }
    return posicion
  }

  func buscar(_ texto: String, cerca: CLLocation?) async throws -> [(nombre: String, direccion: String, posicion: CLLocation)] {
    let peticion = MKLocalSearch.Request()
    peticion.naturalLanguageQuery = texto
    if let cerca {
      peticion.region = MKCoordinateRegion(center: cerca.coordinate, latitudinalMeters: 3000, longitudinalMeters: 3000)
    }
    let respuesta = try await MKLocalSearch(request: peticion).start()
    let sitios = respuesta.mapItems.compactMap { sitio -> (nombre: String, direccion: String, posicion: CLLocation)? in
      guard let posicion = sitio.placemark.location else { return nil }
      return (sitio.name ?? texto, sitio.placemark.title ?? "", posicion)
    }
    guard let cerca else { return sitios }
    return sitios.sorted { $0.posicion.distance(from: cerca) < $1.posicion.distance(from: cerca) }
  }
}

final class OyenteDeUbicacion: NSObject, CLLocationManagerDelegate {
  let posicion = Caja<CLLocation>()
  let fallo = Caja<Bool>()

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    posicion.valor = locations.last
  }
  func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) { fallo.valor = true }
}
