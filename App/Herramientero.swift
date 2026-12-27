import CoreLocation
import UIKit

enum ResultadoHerramienta {
  case datos([String: Any])
  case foto(UIImage)
  /// Texto oficial que se lee sin que la IA lo toque.
  case leerTalCual(hablado: String, enPantalla: String)
}

/// Ejecuta lo que pide la IA. Un fallo no corta la conversación: se le cuenta y ella lo explica.
extension Asistente {
  func ejecutar(_ llamada: Llamada) async -> ResultadoHerramienta {
    guard let herramienta = Herramienta(rawValue: llamada.nombre) else {
      return .datos(["error": "Esa herramienta no existe."])
    }
    do {
      return try await ejecutar(herramienta, llamada)
    } catch {
      return .datos(["error": error.localizedDescription])
    }
  }

  private func ejecutar(_ herramienta: Herramienta, _ d: Llamada) async throws -> ResultadoHerramienta {
    switch herramienta {
    case .mirar:
      try await mirar()
      return try ultimaFoto()
    case .foto_anterior:
      guard fotos.count > 1 else { throw ErrorIA(mensaje: "No hay una foto anterior.") }
      return .foto(fotos[fotos.count - 2])
    case .ver_foto_guardada:
      guard let registro = almacen.registros.first(where: { $0.id == d.texto("id") }), let foto = almacen.foto(registro)
      else { throw ErrorIA(mensaje: "Ese registro no tiene foto.") }
      return .foto(foto)

    case .guardar: return .datos(try await guardar(d))
    case .buscar:
      let hallados = Busqueda.filtrar(
        almacen.registros, coleccion: d.texto("coleccion").flatMap { Coleccion(rawValue: $0) }, texto: d.texto("texto"),
        desde: Fechas.leer(d.texto("desde")), hasta: Fechas.leer(finDelDia(d.texto("hasta"))))
      return .datos(["registros": hallados.map { $0.resumen() }, "encontrados": hallados.count])
    case .modificar:
      let cambiado = almacen.modificar(d.texto("id") ?? "") { registro in
        if let hecho = d.siNo("hecho") { registro.hecho = hecho }
        if let titulo = d.texto("titulo") { registro.titulo = titulo }
        if let detalle = d.texto("detalle") { registro.detalle = detalle }
        if let cantidad = d.numero("cantidad") { registro.cantidad = cantidad }
        if let importe = d.numero("importe") { registro.importe = importe }
        if let vence = Fechas.leer(d.texto("vence")) { registro.vence = vence }
      }
      guard let cambiado else { throw ErrorIA(mensaje: "No encuentro ese registro.") }
      return .datos(cambiado.resumen())
    case .borrar:
      let ids = Set((d.texto("ids") ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
      let vaciar = d.texto("vaciar").flatMap { Coleccion(rawValue: $0) }
      return .datos(["borrados": almacen.borrar { ids.contains($0.id) || $0.coleccion == vaciar }])
    case .sumar:
      let registros = Busqueda.filtrar(
        almacen.registros, coleccion: d.texto("coleccion").flatMap { Coleccion(rawValue: $0) }, texto: d.texto("texto"),
        desde: Fechas.leer(d.texto("desde")), hasta: Fechas.leer(finDelDia(d.texto("hasta"))), limite: 5000)
      return .datos(Busqueda.sumar(registros, importe: d.texto("campo") != "cantidad", agrupar: d.texto("agrupar")))
    case .calcular:
      return .datos(["resultado": try Calculadora.calcular(d.texto("expresion") ?? "")])

    case .recordatorio: return .datos(try await recordatorio(d))
    case .crear_evento:
      guard let inicio = Fechas.leer(d.texto("inicio")) else { throw ErrorIA(mensaje: "Falta la fecha del evento.") }
      try await agenda.crearEvento(
        titulo: d.texto("titulo") ?? "Evento", inicio: inicio, fin: Fechas.leer(d.texto("fin")), lugar: d.texto("lugar"),
        notas: d.texto("notas"))
      return .datos(["ok": true, "inicio": Fechas.hablada(inicio)])
    case .ver_agenda:
      let desde = Fechas.leer(d.texto("desde")) ?? Date()
      let hasta = Fechas.leer(finDelDia(d.texto("hasta"))) ?? desde.addingTimeInterval(86400)
      return .datos(try await agenda.ver(desde: desde, hasta: max(hasta, desde.addingTimeInterval(60))))
    case .temporizador:
      let segundos = d.numero("segundos") ?? 60
      try await agenda.temporizador(segundos: segundos, nombre: d.texto("nombre") ?? "Se ha acabado el tiempo")
      return .datos(["ok": true, "acaba": Fechas.texto(Date().addingTimeInterval(segundos))])
    case .cancelar_temporizadores:
      agenda.cancelarTemporizadores()
      return .datos(["ok": true])

    case .tiempo: return .datos(try await tiempo(d))
    case .abrir_ruta:
      let destino = d.texto("destino") ?? ""
      let hayGoogle = URL(string: "comgooglemaps://").map { UIApplication.shared.canOpenURL($0) } ?? false
      let modo = d.texto("modo").flatMap { ModoRuta(rawValue: $0) } ?? .andando
      guard !destino.isEmpty, let url = Rutas.url(destino: destino, modo: modo, google: usarGoogleMaps && hayGoogle) else {
        throw ErrorIA(mensaje: "No entiendo el destino.")
      }
      return .datos(await abrir(url))
    case .sitios_cerca:
      let aqui = try await lugares.aqui()
      let sitios = try await lugares.buscar(d.texto("busqueda") ?? "restaurante", cerca: aqui).prefix(6)
      return .datos([
        "sitios": sitios.map {
          ["nombre": $0.nombre, "direccion": $0.direccion, "metros": Int($0.posicion.distance(from: aqui))] as [String: Any]
        }
      ])
    case .que_hay_aqui:
      let aqui = try await lugares.aqui().coordinate
      return .datos(
        try await wikipedia(["generator": "geosearch", "ggscoord": "\(aqui.latitude)|\(aqui.longitude)", "ggsradius": "500", "ggslimit": "5"]))
    case .wikipedia:
      return .datos(
        try await wikipedia(["generator": "search", "gsrsearch": d.texto("consulta") ?? "", "gsrlimit": "3"]))
    case .cambiar_moneda:
      let de = (d.texto("de") ?? "EUR").uppercased()
      let a = (d.texto("a") ?? "EUR").uppercased()
      let importe = d.numero("importe") ?? 1
      if de == a { return .datos(["resultado": importe]) }
      let respuesta = Servicios.objeto(try await bajar("https://api.frankfurter.dev/v1/latest", ["base": de, "symbols": a]))
      guard let tipo = (respuesta["rates"] as? [String: Double])?[a] else { throw ErrorIA(mensaje: "No conozco esa moneda.") }
      return .datos(["resultado": (importe * tipo * 100).rounded() / 100, "moneda": a, "fecha_del_tipo": respuesta["date"] ?? ""])
    case .producto_por_codigo:
      let codigo = (d.texto("codigo") ?? "").filter { $0.isASCII && $0.isNumber }
      guard codigo.count >= 8 else { throw ErrorIA(mensaje: "No se lee bien el código de barras.") }
      return .datos(try Servicios.producto(try await bajar("https://world.openfoodfacts.org/api/v2/product/\(codigo).json")))
    case .medicamento: return try await medicamento(d)
    case .proximo_autobus: return .datos(try await autobus(d))

    case .preparar_mensaje:
      let texto = d.texto("texto") ?? ""
      let url: URL?
      switch d.texto("canal") {
      case "correo": url = Servicios.direccion("mailto:", ["subject": d.texto("asunto") ?? "", "body": texto])
      case "sms": url = Servicios.direccion("sms:", ["body": texto])
      default: url = Servicios.direccion("https://wa.me/", ["text": texto])
      }
      guard let url else { throw ErrorIA(mensaje: "No he podido preparar el mensaje.") }
      return .datos(await abrir(url).merging(["enviado": false, "aviso": "Falta que la persona elija a quién y lo envíe."]) { a, _ in a })
    case .compartir_texto:
      compartir = Compartible(cosas: [d.texto("texto") ?? ""])
      return .datos(["ok": true, "nota": "Queda en pantalla para compartir o copiar."])
    case .crear_pdf:
      if !hayFotoReciente { try await mirar() }
      let paginas = min(10, max(1, Int(d.numero("paginas") ?? 1)))
      let archivo = try await Escaner.pdf(Array(fotos.suffix(paginas)), nombre: d.texto("nombre") ?? "documento")
      compartir = Compartible(cosas: [archivo])
      return .datos(["ok": true, "archivo": archivo.lastPathComponent, "donde": "En Archivos, carpeta Gafas IA"])
    case .buscar_objeto: return .datos(try await buscarObjeto(d.texto("objeto") ?? ""))

    case .siguiente_tarjeta:
      let (tarjeta, pendientes) = Repaso.siguiente(almacen.registros, asignatura: d.texto("asignatura"))
      guard let tarjeta else { return .datos(["pendientes": 0, "nota": "No queda nada que repasar por ahora."]) }
      return .datos([
        "id": tarjeta.id, "pregunta": tarjeta.titulo, "respuesta_no_la_digas_aun": tarjeta.detalle ?? "",
        "asignatura": tarjeta.asignatura ?? "", "pendientes": pendientes,
      ])
    case .calificar_tarjeta:
      let cambiada = almacen.modificar(d.texto("id") ?? "") { tarjeta in
        tarjeta.repaso = (tarjeta.repaso ?? Repaso()).tras(nota: Int(d.numero("nota") ?? 0))
      }
      guard let repaso = cambiada?.repaso else { throw ErrorIA(mensaje: "No encuentro esa tarjeta.") }
      return .datos(["ok": true, "vuelve": Fechas.texto(repaso.proxima)])
    case .estadisticas_estudio: return .datos(estadisticas())
    case .cambiar_modo:
      guard let nuevo = d.texto("modo").flatMap({ Modo(rawValue: $0) }) else { throw ErrorIA(mensaje: "Ese modo no existe.") }
      modo = nuevo
      return .datos(["ok": true, "instrucciones_del_modo": nuevo.instrucciones])
    case .ajustar_voz:
      ajustarVoz(d.texto("velocidad") ?? "normal")
      return .datos(["ok": true])
    }
  }

  // MARK: Memoria

  private func ultimaFoto() throws -> ResultadoHerramienta {
    guard let foto = fotos.last else { throw ErrorIA(mensaje: "No hay foto.") }
    return .foto(foto)
  }

  /// "hasta el día 28" incluye el 28 entero.
  private func finDelDia(_ fecha: String?) -> String? { fecha.map { $0.count == 10 ? $0 + "T23:59" : $0 } }

  private func guardar(_ d: Llamada) async throws -> [String: Any] {
    var registro = Registro(
      coleccion: d.texto("coleccion").flatMap { Coleccion(rawValue: $0) } ?? .notas, titulo: d.texto("titulo") ?? "Sin título",
      detalle: d.texto("detalle"), cantidad: d.numero("cantidad"), unidad: d.texto("unidad"), importe: d.numero("importe"),
      asignatura: d.texto("asignatura"), vence: Fechas.leer(d.texto("vence")))
    var avisos: [String] = []
    if d.siNo("con_foto") == true {
      do {
        if !hayFotoReciente { try await mirar() }
        registro.foto = fotos.last.flatMap { almacen.guardarFoto($0) }
      } catch { avisos.append("Sin foto: \(error.localizedDescription)") }
    }
    // El coche siempre se guarda con ubicación, aunque la IA se olvide de pedirla.
    if d.siNo("con_ubicacion") == true || registro.coleccion == .aparcamiento {
      do {
        let aqui = try await lugares.aqui().coordinate
        registro.latitud = aqui.latitude
        registro.longitud = aqui.longitude
      } catch { avisos.append("Sin ubicación: \(error.localizedDescription)") }
    }
    almacen.anadir(registro)
    var datos: [String: Any] = ["ok": true, "id": registro.id]
    if !avisos.isEmpty { datos["avisos"] = avisos }
    return datos
  }

  private func estadisticas() -> [String: Any] {
    let resultados = Dictionary(grouping: almacen.registros.filter { $0.coleccion == .resultados }) { $0.asignatura ?? "sin asignatura" }
    let (_, pendientes) = Repaso.siguiente(almacen.registros, asignatura: nil)
    return [
      "test_por_asignatura": resultados.mapValues { lista -> [String: Any] in
        let notas = lista.sorted { $0.fecha < $1.fecha }.compactMap(\.cantidad)
        return ["veces": lista.count, "media": notas.isEmpty ? 0 : (notas.reduce(0, +) / Double(notas.count)).rounded(), "ultimas": Array(notas.suffix(5))]
      },
      "tarjetas": almacen.registros.filter { $0.coleccion == .tarjetas }.count, "tarjetas_pendientes": pendientes,
    ]
  }

  // MARK: Avisos y calle

  private func recordatorio(_ d: Llamada) async throws -> [String: Any] {
    var sitio: (nombre: String, posicion: CLLocation)?
    if let lugar = d.texto("lugar") {
      let aqui = try? await lugares.aqui()
      if Intencion.normalizar(lugar) == "aqui", let aqui {
        sitio = ("Aquí", aqui)
      } else if let hallado = try await lugares.buscar(lugar, cerca: aqui).first {
        sitio = (hallado.nombre, hallado.posicion)
      } else {
        throw ErrorIA(mensaje: "No encuentro ese sitio.")
      }
    }
    let fecha = Fechas.leer(d.texto("fecha"))
    try await agenda.crearRecordatorio(
      titulo: d.texto("titulo") ?? "Recordatorio", fecha: fecha, lugar: sitio, alSalir: d.texto("al") == "salir",
      repetir: d.texto("repetir"))
    var datos: [String: Any] = ["ok": true]
    if let fecha { datos["avisa"] = Fechas.hablada(fecha) }
    if let sitio { datos["lugar"] = sitio.nombre }
    return datos
  }

  private func tiempo(_ d: Llamada) async throws -> [String: Any] {
    let aqui = try? await lugares.aqui()
    var posicion = aqui
    if let lugar = d.texto("lugar") { posicion = try await lugares.buscar(lugar, cerca: nil).first?.posicion }
    guard let punto = posicion?.coordinate else { throw ErrorIA(mensaje: "No sé de qué sitio mirar el tiempo.") }
    let dias = min(7, max(1, Int(d.numero("dias") ?? 2)))
    let datos = try await bajar(
      "https://api.open-meteo.com/v1/forecast",
      [
        "latitude": String(format: "%.3f", punto.latitude), "longitude": String(format: "%.3f", punto.longitude),
        "current": "temperature_2m,apparent_temperature,weather_code,wind_speed_10m",
        "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max", "timezone": "auto",
        "forecast_days": "\(dias)",
      ])
    return try Servicios.tiempo(datos)
  }

  private func wikipedia(_ consulta: [String: String]) async throws -> [String: Any] {
    let fijos = ["action": "query", "format": "json", "prop": "extracts", "exintro": "1", "explaintext": "1", "exlimit": "5"]
    let datos = try await bajar("https://es.wikipedia.org/w/api.php", fijos.merging(consulta) { _, nuevo in nuevo })
    let articulos = try Servicios.wikipedia(datos)
    return articulos.isEmpty ? ["nota": "Wikipedia no tiene nada."] : ["articulos": articulos]
  }

  private func autobus(_ d: Llamada) async throws -> [String: Any] {
    let archivo = URL.cachesDirectory.appending(path: "tuvisa.zip")
    let edad = (try? archivo.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSinceNow ?? -1e9
    // Los horarios cambian cada día: se bajan una vez por la mañana y se reutilizan.
    if edad < -12 * 3600 || autobuses == nil {
      let zip: Data
      if edad < -12 * 3600 {
        zip = try await bajar(Autobuses.urlHorarios.absoluteString)
        try? zip.write(to: archivo)
      } else {
        zip = try Data(contentsOf: archivo)
      }
      autobuses = try await Task.detached { try Autobuses(zip: zip) }.value
    }
    guard let autobuses else { throw ErrorIA(mensaje: "No tengo los horarios.") }
    let directo = try? await bajar(Autobuses.urlDirecto.absoluteString)
    let aqui = try? await lugares.aqui().coordinate
    let paradas = autobuses.paradas(nombre: d.texto("parada"), latitud: aqui?.latitude, longitud: aqui?.longitude)
    guard !paradas.isEmpty else { throw ErrorIA(mensaje: "No encuentro esa parada en Vitoria.") }
    let linea = d.texto("linea")
    let lista = await Task.detached {
      paradas.map { parada -> [String: Any] in
        let pasos = autobuses.proximos(parada: parada, linea: linea, ahora: Date(), directo: directo)
        return [
          "parada": parada.nombre,
          "autobuses": pasos.map {
            ["linea": $0.linea, "destino": $0.destino, "minutos": $0.minutos, "en_directo": $0.enDirecto] as [String: Any]
          },
        ]
      }
    }.value
    return ["paradas": lista, "nota": "Si en_directo es false es el horario previsto. Di primero la parada más cercana."]
  }

  // MARK: Farmacia

  private func medicamento(_ d: Llamada) async throws -> ResultadoHerramienta {
    let base = "https://cima.aemps.es/cima/rest/"
    let codigo = ([d.texto("codigo")].compactMap { $0 } + codigos).lazy.compactMap { Servicios.codigoNacional(de: $0) }.first
    var ficha: [String: Any] = [:]
    // Si se pide por nombre manda el nombre; el código de la foto solo se usa cuando no hay nombre.
    if let nombre = d.texto("nombre"), d.texto("codigo") == nil {
      let lista = Servicios.objeto(try await bajar(base + "medicamentos", ["nombre": nombre, "comerc": "1"]))
      let registro = Servicios.mejorMedicamento(lista["resultados"] as? [[String: Any]] ?? [], nombre: nombre)
      guard let registro else { throw ErrorIA(mensaje: "CIMA no tiene ningún medicamento comercializado con ese nombre.") }
      ficha = Servicios.objeto(try await bajar(base + "medicamento", ["nregistro": registro]))
    } else if let codigo {
      ficha = Servicios.objeto(try await bajar(base + "medicamento", ["cn": codigo]))
    }
    guard let registro = ficha["nregistro"] as? String else {
      throw ErrorIA(mensaje: "No encuentro ese medicamento en CIMA. Hace falta el nombre o que se vea el código de barras.")
    }

    let sobre = d.texto("sobre")
    var apartado = d.texto("apartado") ?? "resumen"
    if apartado == "resumen" && sobre != nil { apartado = "interacciones" }
    guard let (seccion, titulo) = Servicios.apartados[apartado] else {
      let resumen = Servicios.resumenMedicamento(ficha)
      return .leerTalCual(hablado: resumen, enPantalla: resumen + "\n\nFuente: CIMA, AEMPS.")
    }
    let nombre = (ficha["nombre"] as? String ?? "").capitalized
    let datos = try await bajar(base + "docSegmentado/contenido/1", ["nregistro": registro, "seccion": seccion])
    guard var texto = Servicios.apartado(datos) else {
      throw ErrorIA(mensaje: "La ficha técnica de \(nombre) no tiene ese apartado en CIMA.")
    }
    if let sobre {
      guard let hallado = Servicios.parrafos(texto, sobre: sobre) else {
        let aviso = "La ficha de \(nombre) no menciona \(sobre) en \(titulo). Eso no quiere decir que no haya ninguna relación."
        return .leerTalCual(hablado: aviso, enPantalla: aviso + "\n\nFuente: CIMA, AEMPS.")
      }
      texto = hallado
    }
    // En alto, lo justo; el apartado entero queda en pantalla.
    var corto = String(texto.prefix(700))
    if texto.count > 700 {
      if let punto = corto.lastIndex(of: ".") { corto = String(corto[...punto]) }
      corto += " Tienes el resto en la pantalla."
    }
    let cabecera = "Ficha técnica de \(nombre). \(titulo). "
    return .leerTalCual(hablado: cabecera + corto, enPantalla: cabecera + "\n\n" + texto + "\n\nFuente: CIMA, AEMPS.")
  }

  // MARK: Buscar algo mirando

  private func buscarObjeto(_ objeto: String) async throws -> [String: Any] {
    for _ in 0..<5 {
      try Task.checkCancellation()
      try await mirar()
      guard let foto = fotos.last else { break }
      let pista = try await consultaCorta(
        """
        La persona busca: \(objeto). Mira la foto de lo que tiene delante. Si se ve, empieza por "SI:" y di en una frase \
        dónde está (izquierda, derecha, arriba, abajo, junto a qué). Si no se ve, empieza por "NO:" y di en una frase corta \
        hacia dónde conviene mirar. No inventes.
        """, foto: foto)
      let frase = pista.replacingOccurrences(of: #"^\s*(SI|SÍ|NO):\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
      if Intencion.normalizar(pista).hasPrefix("si ") { return ["encontrado": true, "donde": frase] }
      await decir(frase)
      try await Task.sleep(for: .seconds(1.5))
    }
    return ["encontrado": false, "nota": "Se ha mirado cinco veces. Ofrécete a seguir buscando."]
  }

  // MARK: Internet

  private func bajar(_ base: String, _ datos: [String: String] = [:]) async throws -> Data {
    guard let url = datos.isEmpty ? URL(string: base) : Servicios.direccion(base, datos) else {
      throw ErrorIA(mensaje: "Dirección no válida.")
    }
    var peticion = URLRequest(url: url, timeoutInterval: 25)
    peticion.setValue("GafasIA/2.0 (https://github.com/anderrloo/gafas-ia)", forHTTPHeaderField: "User-Agent")
    do {
      let (contenido, respuesta) = try await URLSession.shared.data(for: peticion)
      guard (respuesta as? HTTPURLResponse)?.statusCode ?? 0 < 400 else {
        throw ErrorIA(mensaje: "El servicio \(url.host() ?? "") no responde bien ahora.")
      }
      return contenido
    } catch let fallo as URLError {
      throw ErrorIA(mensaje: fallo.code == .notConnectedToInternet ? "No hay internet." : "El servicio \(url.host() ?? "") no responde.")
    }
  }
}
