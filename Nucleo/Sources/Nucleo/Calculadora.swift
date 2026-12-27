import Foundation

/// Calcula expresiones como "(12,50 + 8) / 3". Las cuentas las hace el móvil y no la IA,
/// que a veces se equivoca sumando.
struct Calculadora {
  private var signos: [Character]
  private var posicion = 0

  static func calcular(_ expresion: String) throws -> Double {
    let preparada = expresion.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "×", with: "*")
      .replacingOccurrences(of: "x", with: "*").replacingOccurrences(of: "÷", with: "/")
      .replacingOccurrences(of: "€", with: "")
    var calculadora = Calculadora(signos: preparada.filter { !$0.isWhitespace })
    let resultado = try calculadora.suma(0)
    guard calculadora.posicion == calculadora.signos.count, resultado.isFinite else { throw fallo }
    return resultado
  }

  private init(signos: String) { self.signos = Array(signos) }
  private static let fallo = ErrorIA(mensaje: "No entiendo esa cuenta.")
  private var actual: Character? { posicion < signos.count ? signos[posicion] : nil }

  private mutating func suma(_ nivel: Int) throws -> Double {
    guard nivel < 50 else { throw Self.fallo }
    var valor = try producto(nivel)
    while let signo = actual, signo == "+" || signo == "-" {
      posicion += 1
      let otro = try producto(nivel)
      valor = signo == "+" ? valor + otro : valor - otro
    }
    return valor
  }

  private mutating func producto(_ nivel: Int) throws -> Double {
    var valor = try numero(nivel)
    while let signo = actual, signo == "*" || signo == "/" {
      posicion += 1
      let otro = try numero(nivel)
      if signo == "/" && otro == 0 { throw ErrorIA(mensaje: "No se puede dividir entre cero.") }
      valor = signo == "*" ? valor * otro : valor / otro
    }
    return valor
  }

  private mutating func numero(_ nivel: Int) throws -> Double {
    guard nivel < 50 else { throw Self.fallo }
    var valor: Double
    if actual == "-" {
      posicion += 1
      return -(try numero(nivel + 1))
    } else if actual == "(" {
      posicion += 1
      valor = try suma(nivel + 1)
      guard actual == ")" else { throw Self.fallo }
      posicion += 1
    } else {
      let inicio = posicion
      while let signo = actual, signo.isASCII, signo.isNumber || signo == "." { posicion += 1 }
      guard let leido = Double(String(signos[inicio..<posicion])) else { throw Self.fallo }
      valor = leido
    }
    if actual == "%" {
      posicion += 1
      valor /= 100
    }
    return valor
  }
}
