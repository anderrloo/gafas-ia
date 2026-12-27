import Foundation

/// Las gafas y el micrófono avisan desde otros hilos. Esta caja guarda el último valor
/// con un candado para que dos hilos no lo toquen a la vez.
final class Caja<Valor>: @unchecked Sendable {
  private let candado = NSLock()
  private var guardado: Valor?

  var valor: Valor? {
    get {
      candado.lock()
      defer { candado.unlock() }
      return guardado
    }
    set {
      candado.lock()
      defer { candado.unlock() }
      guardado = newValue
    }
  }
}

/// Espera hasta que se cumpla la condición. Devuelve false si se acaba el tiempo.
@MainActor
func esperar(segundos: Double, hasta condicion: @MainActor () throws -> Bool) async throws -> Bool {
  let limite = Date().addingTimeInterval(segundos)
  while Date() < limite {
    if try condicion() { return true }
    try await Task.sleep(for: .milliseconds(50))
  }
  return try condicion()
}
