import Observation
import UIKit

/// La memoria de la app. Se guarda en este iPhone, en un archivo, y las fotos aparte.
@Observable
@MainActor
final class Almacen {
  private(set) var registros: [Registro] = []
  @ObservationIgnored private let carpeta = URL.documentsDirectory.appending(path: "Datos")
  @ObservationIgnored private var archivo: URL { carpeta.appending(path: "memoria.json") }

  init() {
    try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
    guard let datos = try? Data(contentsOf: archivo) else { return }
    do {
      registros = try JSONDecoder().decode([Registro].self, from: datos)
    } catch {
      // Si el archivo no se entiende, se aparta en vez de pisarlo.
      try? FileManager.default.moveItem(at: archivo, to: carpeta.appending(path: "memoria-\(Int(Date().timeIntervalSince1970)).json"))
    }
  }

  func anadir(_ registro: Registro) {
    registros.append(registro)
    if registro.coleccion == .conversaciones {
      let viejas = registros.filter { $0.coleccion == .conversaciones }.dropLast(1000).map(\.id)
      if !viejas.isEmpty { registros.removeAll { viejas.contains($0.id) } }
    }
    escribir()
  }

  @discardableResult
  func modificar(_ id: String, _ cambio: (inout Registro) -> Void) -> Registro? {
    guard let indice = registros.firstIndex(where: { $0.id == id }) else { return nil }
    cambio(&registros[indice])
    escribir()
    return registros[indice]
  }

  @discardableResult
  func borrar(_ condicion: (Registro) -> Bool) -> Int {
    let fuera = registros.filter(condicion)
    for foto in fuera.compactMap(\.foto) { try? FileManager.default.removeItem(at: carpeta.appending(path: foto)) }
    registros.removeAll(where: condicion)
    escribir()
    return fuera.count
  }

  func guardarFoto(_ imagen: UIImage) -> String? {
    let nombre = UUID().uuidString + ".jpg"
    guard let datos = imagen.jpegParaEnviar() else { return nil }
    return (try? datos.write(to: carpeta.appending(path: nombre))) == nil ? nil : nombre
  }

  func foto(_ registro: Registro) -> UIImage? {
    registro.foto.flatMap { UIImage(contentsOfFile: carpeta.appending(path: $0).path) }
  }

  /// Copia de toda la memoria para guardarla fuera.
  func copia() -> URL { archivo }

  private func escribir() {
    try? JSONEncoder().encode(registros).write(to: archivo, options: .atomic)
  }
}
