import XCTest

@testable import Nucleo

final class NucleoTests: XCTestCase {
  // MARK: Entender la frase

  func testCuandoHaceFalteFoto() {
    for si in ["¿Qué compro de todo esto?", "Llévame a esta dirección", "Léeme el cartel", "¿Cuánto cuesta ese?"] {
      XCTAssertTrue(Intencion.necesitaFoto(si), si)
    }
    for no in [
      "¿Cómo llego a la estación de tren?", "¿Cómo está el tiempo?", "¿Qué hago esta noche?", "Pon diez minutos",
      "¿Qué cafeterías hay por aquí?",
    ] { XCTAssertFalse(Intencion.necesitaFoto(no), no) }
  }

  func testOrdenesYPalabraDeActivacion() {
    XCTAssertEqual(Intencion.ordenLocal("¡Repite!"), .repetir)
    XCTAssertEqual(Intencion.ordenLocal("Más despacio."), .masDespacio)
    XCTAssertNil(Intencion.ordenLocal("Para mañana apunta leche"))
    XCTAssertEqual(Intencion.despuesDe("oye gafas", en: "vale Oye, gafas ¿qué hora es?"), "¿qué hora es?")
    XCTAssertEqual(Intencion.despuesDe("oye gafas", en: "Oye gafas"), "")
    XCTAssertNil(Intencion.despuesDe("oye gafas", en: "las gafas nuevas"))
  }

  func testPronunciacionPorIdiomas() {
    XCTAssertEqual(
      Pronunciacion.trozos("Se dice [[it:grazie mille]]. Fácil."),
      [
        TrozoDeVoz(idioma: "es", texto: "Se dice"), TrozoDeVoz(idioma: "it", texto: "grazie mille"),
        TrozoDeVoz(idioma: "es", texto: ". Fácil."),
      ])
    XCTAssertEqual(Pronunciacion.paraPantalla("Se dice [[it:grazie]]."), "Se dice grazie.")
    XCTAssertEqual(Intencion.limpiarParaVoz(" **Coge** el `tercero` \n"), "Coge el tercero")
  }

  // MARK: Gemini

  func testConversacionConHerramientas() throws {
    let json = #"""
      {"candidates":[{"content":{"role":"model","parts":[
      {"text":"pienso","thought":true},
      {"functionCall":{"id":"a1","name":"guardar","args":{"titulo":"leche","importe":"1,20","con_foto":true}},"thoughtSignature":"XYZ"}]}}]}
      """#
    let respuesta = try Gemini.interpretar(estado: 200, datos: Data(json.utf8))
    XCTAssertEqual(respuesta.texto, "")
    let llamada = try XCTUnwrap(respuesta.llamadas.first)
    XCTAssertEqual(llamada.numero("importe"), 1.2)
    XCTAssertEqual(llamada.siNo("con_foto"), true)

    let cuerpo = try Gemini.cuerpo(
      instrucciones: "hola",
      contenidos: [Gemini.mensaje("apunta", fotos: [Data([1])]), respuesta.crudo, Gemini.resultados([(llamada, ["ok": true])])],
      herramientas: Herramienta.para(.general))
    let texto = String(decoding: cuerpo, as: UTF8.self)
    // La firma tiene que volver a Gemini o rechaza la petición.
    XCTAssertTrue(texto.contains("XYZ") && texto.contains("functionResponse") && texto.contains("a1"))
    XCTAssertEqual(Herramienta.para(.general).count, Herramienta.allCases.count)
    XCTAssertTrue(Herramienta.para(.interprete).isEmpty)
  }

  func testExplicaLosErrores() {
    func mensaje(_ estado: Int, _ json: String) -> String {
      do {
        _ = try Gemini.interpretar(estado: estado, datos: Data(json.utf8))
        return ""
      } catch { return error.localizedDescription }
    }
    XCTAssertTrue(mensaje(429, "").contains("tope gratis"))
    XCTAssertTrue(mensaje(400, #"{"error":{"message":"API key not valid."}}"#).contains("no es válida"))
    XCTAssertTrue(mensaje(200, "{}").contains("no ha dado respuesta"))
  }

  func testInstruccionesLlevanModoYPerfil() {
    let texto = Instrucciones.texto(
      modo: .interprete, perfil: "Sin cebolla", personalidad: .directa, idioma: .italiano, ahora: Date(), manosLibres: true)
    for trozo in ["Sin cebolla", "italiano", "mínimas palabras", "bolsillo", "exámenes"] { XCTAssertTrue(texto.contains(trozo), trozo) }
  }

  // MARK: Cuentas, memoria y repaso

  func testCalculadora() throws {
    XCTAssertEqual(try Calculadora.calcular("(12,50 + 8) / 4"), 5.125, accuracy: 0.0001)
    XCTAssertEqual(try Calculadora.calcular("-3 * -(2+1)"), 9)
    XCTAssertEqual(try Calculadora.calcular("200 * 21%"), 42, accuracy: 0.0001)
    for mala in ["", "2+", "1/0", "hola", "(2", "2..3", String(repeating: "(", count: 500)] {
      XCTAssertThrowsError(try Calculadora.calcular(mala), mala)
    }
  }

  func testBuscarYSumar() {
    let hoy = Date()
    let datos = [
      Registro(coleccion: .precios, titulo: "Yogur natural", detalle: "Mercado", importe: 1.2, fecha: hoy.addingTimeInterval(-86400)),
      Registro(coleccion: .precios, titulo: "Yogur natural", importe: 1.5, fecha: hoy),
      Registro(coleccion: .carrito, titulo: "Leche", cantidad: 3, importe: 0.9, fecha: hoy),
      Registro(coleccion: .objetos, titulo: "Llaves", detalle: "en el cajón de la entrada", fecha: hoy),
    ]
    XCTAssertEqual(Busqueda.filtrar(datos, texto: "¿dónde están mis llaves?").first?.titulo, "Llaves")
    XCTAssertEqual(Busqueda.filtrar(datos, coleccion: .precios, texto: "yogures").first?.importe, 1.5)
    XCTAssertEqual(Busqueda.sumar(Busqueda.filtrar(datos, coleccion: .carrito), importe: true, agrupar: nil)["total"] as? Double, 2.7)
    XCTAssertTrue(Busqueda.filtrar(datos, texto: "paraguas").isEmpty)
  }

  func testRepasoEspaciado() {
    let hoy = Date()
    let primero = Repaso().tras(nota: 5, ahora: hoy)
    let segundo = primero.tras(nota: 5, ahora: hoy)
    XCTAssertEqual(primero.dias, 1)
    XCTAssertEqual(segundo.dias, 4)
    XCTAssertGreaterThan(segundo.tras(nota: 4, ahora: hoy).dias, 4)
    let fallo = segundo.tras(nota: 1, ahora: hoy)
    XCTAssertEqual(fallo.aciertos, 0)
    XCTAssertLessThan(fallo.proxima.timeIntervalSince(hoy), 3600)

    let nueva = Registro(coleccion: .tarjetas, titulo: "¿AINE?", detalle: "Inhibe\tCOX", asignatura: "Farmacología")
    var aplazada = nueva
    aplazada.id = "otra"
    aplazada.repaso = segundo
    let (toca, pendientes) = Repaso.siguiente([aplazada, nueva], asignatura: "farmacologia", ahora: hoy)
    XCTAssertEqual(toca?.id, nueva.id)
    XCTAssertEqual(pendientes, 1)
    XCTAssertTrue(Repaso.paraAnki([nueva]).contains("\"¿AINE?\"\t\"Inhibe COX\"\tFarmacología"))
  }

  func testFechasIdaYVuelta() throws {
    let fecha = try XCTUnwrap(Fechas.leer("2026-12-31T18:30"))
    XCTAssertEqual(Fechas.texto(fecha), "2026-12-31T18:30")
    XCTAssertNotNil(Fechas.leer("2026-12-31"))
    XCTAssertNil(Fechas.leer("mañana"))
  }

  // MARK: Servicios

  func testMedicamentos() {
    XCTAssertEqual(Servicios.codigoNacional(de: "8470007127298"), "712729")
    XCTAssertEqual(Servicios.codigoNacional(de: "010847000712729817261231"), "712729")
    XCTAssertEqual(Servicios.codigoNacional(de: "712729.8"), "712729")
    XCTAssertNil(Servicios.codigoNacional(de: "8480000160072"))
    let html = "<div>\r\n<p style=\"a\">Absorci&#243;n&#xa0;r&aacute;pida</p><ul><li>Con <u>litio</u>: vigilar &lt;1</li></ul></div>"
    let texto = Servicios.sinHTML(html)
    XCTAssertTrue(texto.hasPrefix("Absorción r"))
    XCTAssertEqual(Servicios.parrafos(texto, sobre: "Litio"), "Con litio: vigilar <1")
    XCTAssertNil(Servicios.parrafos(texto, sobre: "warfarina"))
  }

  func testPrefiereElMedicamentoSinCombinar() {
    let lista: [[String: Any]] = [
      ["nregistro": "1", "nombre": "GRIPPOSTAD CON IBUPROFENO", "vtm": ["nombre": "ibuprofeno + fenilefrina"]],
      ["nregistro": "2", "nombre": "IBUPROFENO CINFA", "vtm": ["nombre": "ibuprofeno"]],
      ["nregistro": "3", "nombre": "IBUPROFENO KERN", "vtm": ["nombre": "ibuprofeno"]],
    ]
    XCTAssertEqual(Servicios.mejorMedicamento(lista, nombre: "Ibuprofeno"), "2")
    XCTAssertNil(Servicios.mejorMedicamento([], nombre: "x"))
  }

  func testRutas() throws {
    let google = try XCTUnwrap(Rutas.url(destino: "Plaza España, Vitoria", modo: .andando, google: true)).absoluteString
    XCTAssertTrue(google.contains("travelmode=walking") && google.contains("dir_action=navigate"))
    XCTAssertFalse(google.contains(" "))
  }

  func testRetrasosDeAutobus() {
    // entidad { trip_update { trip { trip_id "T1" } stop_time_update { arrival { delay -5 } stop_id "10" } } }
    let retraso: [UInt8] = [0x08] + [0xfb] + [UInt8](repeating: 0xff, count: 8) + [0x01]
    let parada: [UInt8] = [0x12, UInt8(retraso.count)] + retraso + [0x22, 2] + Array("10".utf8)
    let viaje: [UInt8] = [0x0a, 4, 0x0a, 2] + Array("T1".utf8) + [0x12, UInt8(parada.count)] + parada
    let entidad: [UInt8] = [0x0a, 1, 0x31, 0x1a, UInt8(viaje.count)] + viaje
    let datos = Data([0x12, UInt8(entidad.count)] + entidad)
    XCTAssertEqual(Autobuses.retrasos(datos)["T1"]?["10"], -5)
    XCTAssertTrue(Autobuses.retrasos(Data([0x12, 0xff, 0xff])).isEmpty)
    XCTAssertEqual(CSV.campos("1,\"Plaza, la\",3"), ["1", "Plaza, la", "3"])
  }

  func testHayCienIdeas() {
    XCTAssertEqual(Idea.todas.map(\.numero), Array(1...100))
    XCTAssertEqual(Set(Idea.todas.map(\.titulo)).count, 100)
  }
}

/// Pruebas contra los servicios de verdad. Solo corren si se pide (SERVICIOS=1), porque dependen de la red.
final class ServiciosRealesTests: XCTestCase {
  override func setUpWithError() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["SERVICIOS"] == "1")
  }

  private func bajar(_ direccion: String) async throws -> Data {
    var peticion = URLRequest(url: try XCTUnwrap(URL(string: direccion)), timeoutInterval: 60)
    peticion.setValue("GafasIA/2.0 (https://github.com/anderrloo/gafas-ia)", forHTTPHeaderField: "User-Agent")
    return try await URLSession.shared.data(for: peticion).0
  }

  func testAutobusesDeVitoria() async throws {
    let autobuses = try Autobuses(zip: try await bajar(Autobuses.urlHorarios.absoluteString))
    XCTAssertGreaterThan(autobuses.paradas.count, 200)
    let directo = try await bajar(Autobuses.urlDirecto.absoluteString)
    let inicio = Date()
    var total = 0
    var enDirecto = 0
    for parada in autobuses.paradas(nombre: nil, latitud: 42.8467, longitud: -2.6716) {
      let pasos = autobuses.proximos(parada: parada, linea: nil, ahora: Date(), directo: directo)
      total += pasos.count
      enDirecto += pasos.filter(\.enDirecto).count
      print("PARADA", parada.nombre, pasos.map { "L\($0.linea) \($0.destino) \($0.minutos) min \($0.enDirecto ? "directo" : "horario")" })
    }
    print("AUTOBUS total \(total), en directo \(enDirecto), viajes con retraso \(Autobuses.retrasos(directo).count), \(Date().timeIntervalSince(inicio)) s")
  }

  func testMedicamentoReal() async throws {
    let ficha = Servicios.objeto(try await bajar("https://cima.aemps.es/cima/rest/medicamento?cn=712729"))
    let resumen = Servicios.resumenMedicamento(ficha)
    print("CIMA", resumen)
    XCTAssertTrue(resumen.lowercased().contains("acetilsalicilico"))
    let seccion = try await bajar("https://cima.aemps.es/cima/rest/docSegmentado/contenido/1?nregistro=62825&seccion=4.5")
    let texto = try XCTUnwrap(Servicios.apartado(seccion))
    print("CIMA 4.5", texto.prefix(200))
    XCTAssertFalse(texto.contains("<") && texto.contains("style="))
    XCTAssertNotNil(Servicios.parrafos(texto, sobre: "metotrexato"))
  }

  func testTiempoYProducto() async throws {
    let tiempo = try Servicios.tiempo(
      try await bajar(
        "https://api.open-meteo.com/v1/forecast?latitude=42.85&longitude=-2.67&current=temperature_2m,apparent_temperature,weather_code,wind_speed_10m&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max&timezone=auto&forecast_days=2"))
    XCTAssertEqual((tiempo["dias"] as? [Any])?.count, 2)
    let producto = try Servicios.producto(try await bajar("https://world.openfoodfacts.org/api/v2/product/8480000160072.json"))
    print("PRODUCTO", producto)
    XCTAssertEqual(producto["marca"] as? String, "Hacendado")
  }
}
