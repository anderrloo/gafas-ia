import Compression
import Foundation

/// Lee un archivo .zip. iOS no trae una función para esto, así que se hace a mano.
enum Zip {
  static func extraer(_ zip: Data, _ nombres: Set<String>) throws -> [String: Data] {
    let bytes = [UInt8](zip)
    let fallo = ErrorIA(mensaje: "El archivo de horarios está dañado.")
    func n2(_ p: Int) throws -> Int {
      guard p >= 0, p + 2 <= bytes.count else { throw fallo }
      return Int(bytes[p]) | Int(bytes[p + 1]) << 8
    }
    func n4(_ p: Int) throws -> Int { try n2(p) | n2(p + 2) << 16 }

    // El índice del zip está al final. Se busca su marca desde atrás.
    var fin = bytes.count - 22
    while fin >= 0, try n4(fin) != 0x0605_4b50 { fin -= 1 }
    guard fin >= 0 else { throw fallo }
    var posicion = try n4(fin + 16)
    var salida: [String: Data] = [:]
    for _ in 0..<(try n2(fin + 10)) {
      guard try n4(posicion) == 0x0201_4b50 else { throw fallo }
      let metodo = try n2(posicion + 10)
      let comprimido = try n4(posicion + 20)
      let real = try n4(posicion + 24)
      let largoNombre = try n2(posicion + 28)
      let local = try n4(posicion + 42)
      guard posicion + 46 + largoNombre <= bytes.count else { throw fallo }
      let nombre = String(decoding: bytes[(posicion + 46)..<(posicion + 46 + largoNombre)], as: UTF8.self)
      posicion += try 46 + largoNombre + n2(posicion + 30) + n2(posicion + 32)
      guard nombres.contains(nombre) else { continue }

      let inicio = try local + 30 + n2(local + 26) + n2(local + 28)
      guard inicio + comprimido <= bytes.count, real < 200_000_000 else { throw fallo }
      if metodo == 0 {
        salida[nombre] = Data(bytes[inicio..<(inicio + comprimido)])
      } else if metodo == 8 {
        var destino = [UInt8](repeating: 0, count: max(real, 1))
        let escritos = bytes[inicio..<(inicio + comprimido)].withUnsafeBufferPointer { origen in
          compression_decode_buffer(&destino, real, origen.baseAddress!, comprimido, nil, COMPRESSION_ZLIB)
        }
        guard escritos == real else { throw fallo }
        salida[nombre] = Data(destino.prefix(real))
      }
    }
    return salida
  }
}

/// Lee una tabla CSV y da cada fila como diccionario.
enum CSV {
  static func filas(_ datos: Data) -> [[String: String]] {
    let lineas = String(decoding: datos, as: UTF8.self).split(whereSeparator: \.isNewline)
    guard let cabecera = lineas.first else { return [] }
    let nombres = campos(cabecera).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF} ")) }
    return lineas.dropFirst().map { Dictionary(zip(nombres, campos($0)), uniquingKeysWith: { a, _ in a }) }
  }

  static func campos(_ linea: Substring) -> [String] {
    guard linea.contains("\"") else { return linea.split(separator: ",", omittingEmptySubsequences: false).map(String.init) }
    var salida = [""]
    var dentro = false
    for letra in linea {
      if letra == "\"" { dentro.toggle() } else if letra == "," && !dentro { salida.append("") } else { salida[salida.count - 1].append(letra) }
    }
    return salida
  }
}

/// Horarios y retrasos de los autobuses de Vitoria-Gasteiz, con los datos abiertos del Ayuntamiento.
struct Autobuses {
  static let urlHorarios = URL(string: "https://www.vitoria-gasteiz.org/we001/http/vgTransit/google_transit.zip")!
  static let urlDirecto = URL(string: "https://www.vitoria-gasteiz.org/we001/http/vgTransit/realTime/tripUpdates.pb")!

  struct Parada: Equatable {
    let id: String
    let nombre: String
    let latitud: Double
    let longitud: Double
  }
  struct Paso: Equatable {
    let linea: String
    let destino: String
    let minutos: Int
    let enDirecto: Bool
  }
  private struct Viaje {
    let linea: String
    let destino: String
    let servicio: String
  }

  let paradas: [Parada]
  private let viajes: [String: Viaje]
  private let servicios: [String: Set<String>]
  private let horas: Data

  init(zip: Data) throws {
    let archivos = try Zip.extraer(zip, ["stops.txt", "routes.txt", "trips.txt", "calendar_dates.txt", "stop_times.txt"])
    guard let paradas = archivos["stops.txt"], let lineas = archivos["routes.txt"], let viajes = archivos["trips.txt"],
      let fechas = archivos["calendar_dates.txt"], let horas = archivos["stop_times.txt"]
    else { throw ErrorIA(mensaje: "Faltan datos en los horarios de autobús.") }
    self.paradas = CSV.filas(paradas).compactMap { fila in
      guard let id = fila["stop_id"], let nombre = fila["stop_name"], let latitud = fila["stop_lat"].flatMap(Double.init),
        let longitud = fila["stop_lon"].flatMap(Double.init)
      else { return nil }
      return Parada(id: id, nombre: nombre, latitud: latitud, longitud: longitud)
    }
    let nombres = Dictionary(
      CSV.filas(lineas).map { ($0["route_id"] ?? "", $0["route_short_name"] ?? "") }, uniquingKeysWith: { a, _ in a })
    self.viajes = Dictionary(
      CSV.filas(viajes).compactMap { fila in
        guard let id = fila["trip_id"], let servicio = fila["service_id"] else { return nil }
        let linea = fila["route_id"] ?? ""
        return (id, Viaje(linea: nombres[linea] ?? linea, destino: fila["trip_headsign"] ?? "", servicio: servicio))
      }, uniquingKeysWith: { a, _ in a })
    var porDia: [String: Set<String>] = [:]
    for fila in CSV.filas(fechas) where fila["exception_type"] == "1" {
      porDia[fila["date"] ?? "", default: []].insert(fila["service_id"] ?? "")
    }
    servicios = porDia
    self.horas = horas
  }

  /// Las paradas que coinciden con el nombre o, si no hay nombre, las más cercanas.
  func paradas(nombre: String?, latitud: Double?, longitud: Double?) -> [Parada] {
    func distancia(_ parada: Parada) -> Double {
      guard let latitud, let longitud else { return 0 }
      let y = (parada.latitud - latitud) * 111_320
      let x = (parada.longitud - longitud) * 111_320 * cos(latitud * .pi / 180)
      return (x * x + y * y).squareRoot()
    }
    var elegidas = paradas
    if let nombre {
      let palabras = Intencion.normalizar(nombre).split(separator: " ").map(String.init)
      elegidas = paradas.filter { parada in
        let texto = Intencion.normalizar(parada.nombre)
        return parada.id == nombre || palabras.allSatisfy { texto.contains($0) }
      }
    } else if latitud == nil {
      return []
    }
    return Array(elegidas.sorted { distancia($0) < distancia($1) }.prefix(4))
  }

  /// Los próximos autobuses de una parada. `directo` es el archivo de retrasos, si se ha podido bajar.
  func proximos(parada: Parada, linea: String?, ahora: Date, directo: Data?, limite: Int = 5) -> [Paso] {
    var calendario = Calendar(identifier: .gregorian)
    calendario.timeZone = TimeZone(identifier: "Europe/Madrid")!
    let dia = calendario.dateComponents([.year, .month, .day, .hour, .minute, .second], from: ahora)
    let hoy = String(format: "%04d%02d%02d", dia.year!, dia.month!, dia.day!)
    let segundos = dia.hour! * 3600 + dia.minute! * 60 + dia.second!
    let activos = servicios[hoy] ?? []
    let retrasos = directo.map { Self.retrasos($0) } ?? [:]
    let lineaBuscada = linea.map { Intencion.normalizar($0).replacingOccurrences(of: "linea ", with: "") }

    // stop_times tiene más de cien mil filas: se buscan solo las de esta parada.
    var pasos: [(Int, Paso)] = []
    let marca = Data(",\(parada.id),".utf8)
    var desde = horas.startIndex
    while let hallado = horas.range(of: marca, in: desde..<horas.endIndex) {
      let inicio = horas[..<hallado.lowerBound].lastIndex(of: 10).map { $0 + 1 } ?? horas.startIndex
      let fin = horas[hallado.upperBound...].firstIndex(of: 10) ?? horas.endIndex
      desde = fin
      let campos = CSV.campos(Substring(decoding: horas[inicio..<fin], as: UTF8.self))
      guard campos.count > 3, campos[1] == parada.id, let viaje = viajes[campos[0]], activos.contains(viaje.servicio),
        lineaBuscada == nil || Intencion.normalizar(viaje.linea) == lineaBuscada
      else { continue }
      let partes = campos[3].split(separator: ":").compactMap { Int($0) }
      guard partes.count == 3 else { continue }
      let retraso = retrasos[campos[0]].flatMap { $0[parada.id] ?? $0[""] }
      let espera = partes[0] * 3600 + partes[1] * 60 + partes[2] + (retraso ?? 0) - segundos
      guard espera > -30, espera < 3 * 3600 else { continue }
      pasos.append(
        (espera, Paso(linea: viaje.linea, destino: viaje.destino, minutos: max(0, espera / 60), enDirecto: retraso != nil)))
    }
    return pasos.sorted { $0.0 < $1.0 }.prefix(limite).map(\.1)
  }

  /// Retraso en segundos de cada viaje, por parada. La clave "" es el último retraso conocido del viaje.
  static func retrasos(_ datos: Data) -> [String: [String: Int]] {
    var salida: [String: [String: Int]] = [:]
    for entidad in Protobuf.campos(datos) where entidad.numero == 2 {
      for aviso in Protobuf.campos(entidad.datos) where aviso.numero == 3 {
        var viaje = ""
        var porParada: [String: Int] = [:]
        for campo in Protobuf.campos(aviso.datos) {
          if campo.numero == 1 {
            viaje = Protobuf.campos(campo.datos).first { $0.numero == 1 }.map { String(decoding: $0.datos, as: UTF8.self) } ?? ""
          } else if campo.numero == 2 {
            var parada = ""
            var retraso: Int?
            for dato in Protobuf.campos(campo.datos) {
              if dato.numero == 4 { parada = String(decoding: dato.datos, as: UTF8.self) }
              if dato.numero == 2 || dato.numero == 3 {
                retraso = Protobuf.campos(dato.datos).first { $0.numero == 1 }.map { Int($0.entero) } ?? retraso
              }
            }
            if let retraso {
              porParada[parada] = retraso
              porParada[""] = retraso
            }
          }
        }
        if !viaje.isEmpty { salida[viaje] = porParada }
      }
    }
    return salida
  }
}

/// Lector mínimo del formato binario que usa el transporte público en tiempo real.
enum Protobuf {
  struct Campo {
    let numero: Int
    let entero: Int64
    let datos: Data
  }

  static func campos(_ datos: Data) -> [Campo] {
    let bytes = [UInt8](datos)
    var p = 0
    func entero() -> UInt64? {
      var valor: UInt64 = 0
      for paso in 0..<10 {
        guard p < bytes.count else { return nil }
        let byte = bytes[p]
        p += 1
        valor |= UInt64(byte & 0x7f) << (UInt64(paso) * 7)
        if byte & 0x80 == 0 { return valor }
      }
      return nil
    }
    var salida: [Campo] = []
    while p < bytes.count, let clave = entero() {
      let numero = Int(clave >> 3)
      switch clave & 7 {
      case 0:
        guard let valor = entero() else { return salida }
        salida.append(Campo(numero: numero, entero: Int64(bitPattern: valor), datos: Data()))
      case 1: p += 8
      case 5: p += 4
      case 2:
        guard let largo = entero(), largo <= UInt64(bytes.count - p) else { return salida }
        salida.append(Campo(numero: numero, entero: 0, datos: Data(bytes[p..<(p + Int(largo))])))
        p += Int(largo)
      default: return salida
      }
    }
    return salida
  }
}
