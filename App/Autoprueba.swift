#if DEBUG
  import CoreImage.CIFilterBuiltins
  import UIKit

  /// Solo en las pruebas de GitHub: ejecuta las herramientas en un iPhone simulado y escribe qué ha pasado.
  /// En la app que se instala este archivo no existe.
  extension Asistente {
    func autoprueba() async {
      func probar(_ nombre: Herramienta, _ datos: [String: Any] = [:], _ vale: ([String: Any], String) -> Bool = { d, _ in d["error"] == nil }) async -> [String: Any] {
        var salida: [String: Any] = [:]
        var texto = ""
        switch await ejecutar(Llamada(id: nil, nombre: nombre.rawValue, datos: datos)) {
        case .datos(let d): salida = d
        case .foto(let foto): texto = "foto \(foto.size)"
        case .leerTalCual(let hablado, _): texto = hablado
        }
        let visto = texto.isEmpty ? "\(salida)" : texto
        Self.anotar(vale(salida, texto), nombre.rawValue, visto)
        return salida
      }

      // Memoria
      let leche = await probar(.guardar, ["coleccion": "carrito", "titulo": "Leche", "importe": "1,10", "cantidad": 2])
      _ = await probar(.sumar, ["coleccion": "carrito", "campo": "importe"]) { d, _ in d["total"] as? Double == 2.2 }
      _ = await probar(.modificar, ["id": leche["id"] ?? "", "hecho": true]) { d, _ in d["hecho"] as? Bool == true }
      _ = await probar(.guardar, ["coleccion": "aparcamiento", "titulo": "Coche"]) { d, _ in d["avisos"] == nil && d["id"] != nil }
      _ = await probar(.buscar, ["texto": "dónde está mi coche"]) { d, _ in d["encontrados"] as? Int == 1 && "\(d)".contains("coordenadas") }
      _ = await probar(.calcular, ["expresion": "(3,60/2)*5"]) { d, _ in d["resultado"] as? Double == 9 }

      // Estudio
      _ = await probar(.guardar, ["coleccion": "tarjetas", "titulo": "¿Diana de la warfarina?", "detalle": "VKORC1", "asignatura": "Farmacología"])
      let tarjeta = await probar(.siguiente_tarjeta, ["asignatura": "farmacologia"]) { d, _ in d["pendientes"] as? Int == 1 }
      _ = await probar(.calificar_tarjeta, ["id": tarjeta["id"] ?? "", "nota": 4])
      _ = await probar(.siguiente_tarjeta) { d, _ in d["pendientes"] as? Int == 0 }
      _ = await probar(.guardar, ["coleccion": "resultados", "titulo": "Test 1", "cantidad": 80, "asignatura": "Farmacología"])
      _ = await probar(.estadisticas_estudio) { d, _ in "\(d)".contains("80") }

      // iPhone
      let manana = Fechas.texto(Date().addingTimeInterval(86400))
      _ = await probar(.crear_evento, ["titulo": "Dentista", "inicio": manana])
      _ = await probar(.recordatorio, ["titulo": "Comprar billete", "fecha": manana, "repetir": "semanal"])
      _ = await probar(.recordatorio, ["titulo": "Comprar leche", "lugar": "aqui", "al": "llegar"])
      _ = await probar(.ver_agenda, ["desde": Fechas.texto(Date()), "hasta": String(manana.prefix(10))]) { d, _ in
        "\(d)".contains("Dentista") && "\(d)".contains("Comprar billete")
      }

      // Internet
      _ = await probar(.tiempo, ["dias": 2]) { d, _ in d["dias"] != nil }
      _ = await probar(.tiempo, ["lugar": "Turín"]) { d, _ in d["dias"] != nil }
      _ = await probar(.sitios_cerca, ["busqueda": "farmacia"]) { d, _ in (d["sitios"] as? [Any])?.isEmpty == false }
      _ = await probar(.que_hay_aqui)
      _ = await probar(.wikipedia, ["consulta": "Artium"])
      _ = await probar(.cambiar_moneda, ["importe": 10, "de": "USD", "a": "EUR"]) { d, _ in d["resultado"] as? Double ?? 0 > 5 }
      _ = await probar(.producto_por_codigo, ["codigo": "8480000160072"])
      _ = await probar(.medicamento, ["codigo": "8470007127298"]) { _, t in t.contains("ATC N02BA51") }
      _ = await probar(.medicamento, ["nombre": "ibuprofeno", "sobre": "litio"]) { _, t in t.lowercased().contains("litio") }
      _ = await probar(.medicamento, ["nombre": "ibuprofeno", "apartado": "mecanismo"]) { _, t in t.contains("Farmacodinamia") }
      _ = await probar(.medicamento, ["nombre": "noexistenunca"]) { d, _ in d["error"] != nil }
      _ = await probar(.proximo_autobus) { d, _ in "\(d)".contains("minutos") }

      // Fotos: un QR de prueba
      let filtro = CIFilter.qrCodeGenerator()
      filtro.message = Data("https://ejemplo.eus".utf8)
      if let qr = filtro.outputImage?.transformed(by: .init(scaleX: 12, y: 12)), let cg = CIContext().createCGImage(qr, from: qr.extent) {
        let lienzo = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 800)).image { dibujo in
          UIColor.white.setFill()
          dibujo.fill(CGRect(x: 0, y: 0, width: 600, height: 800))
          UIImage(cgImage: cg).draw(in: CGRect(x: 120, y: 200, width: 360, height: 360))
        }
        await anadirFoto(lienzo)
        await anadirFoto(lienzo)
        Self.anotar(codigos == ["https://ejemplo.eus"], "leer código QR", "\(codigos)")
        _ = await probar(.foto_anterior) { _, t in t.contains("foto") }
        _ = await probar(.guardar, ["coleccion": "viajes", "titulo": "Recuerdo", "con_foto": true, "con_ubicacion": true]) { d, _ in d["avisos"] == nil }
        Self.anotar(almacen.registros.last.flatMap { almacen.foto($0) } != nil, "foto guardada", "")
        _ = await probar(.crear_pdf, ["nombre": "prueba", "paginas": 2])
        compartir = nil
      }
      _ = await probar(.mirar) { d, _ in "\(d["error"] ?? "")".contains("vincula") }
      _ = await probar(.cambiar_modo, ["modo": "estudio"])
      _ = await probar(.ajustar_voz, ["velocidad": "mas_lenta"])
      _ = await probar(.borrar, ["vaciar": "carrito"]) { d, _ in d["borrados"] as? Int == 1 }

      // La conversación entera con una IA simulada: pide guardar algo y después contesta.
      modo = .general
      velocidad = 0.6
      URLProtocol.registerClass(GeminiSimulado.self)
      let teniaClave = tieneClave
      if !teniaClave { guardarClave("clave-de-prueba") }
      Self.anotar(tieneClave, "llavero", "")
      usar("apunta huevos en la compra", conFoto: true, imagen: fotos.last)
      _ = try? await esperar(segundos: 40) { self.fase == .quieto && !self.respuesta.isEmpty }
      Self.anotar(respuesta == "Hecho, grazie.", "conversación", "respuesta «\(respuesta)» error \(error ?? "ninguno")")
      Self.anotar(almacen.registros.contains { $0.titulo == "Huevos" && $0.coleccion == .compra }, "la IA guarda", "")
      Self.anotar(GeminiSimulado.fallo.valor == nil, "formato de Gemini", GeminiSimulado.fallo.valor ?? "")
      URLProtocol.unregisterClass(GeminiSimulado.self)
      if !teniaClave { guardarClave("") }
      almacen.borrar { _ in true }

      // Una lista de ejemplo para la captura de Mis cosas.
      almacen.anadir(Registro(coleccion: .compra, titulo: "Huevos"))
      almacen.anadir(Registro(coleccion: .aparcamiento, titulo: "Coche", latitud: 42.8467, longitud: -2.6716))
      almacen.anadir(Registro(coleccion: .tarjetas, titulo: "¿Diana de la warfarina?", detalle: "VKORC1", asignatura: "Farmacología"))
      Self.escribir("AUTOPRUEBA FIN")
    }

    private static func anotar(_ bien: Bool, _ que: String, _ detalle: String) {
      let corto = detalle.replacingOccurrences(of: "\n", with: " ").prefix(260)
      escribir("AUTOPRUEBA \(bien ? "OK   " : "FALLO") \(que): \(corto)")
    }
    private static func escribir(_ linea: String) { FileHandle.standardError.write(Data((linea + "\n").utf8)) }
  }

  /// Hace de Gemini: comprueba que las peticiones llevan lo que tienen que llevar.
  final class GeminiSimulado: URLProtocol {
    static let fallo = Caja<String>()
    static let vuelta = Caja<Int>()

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host() == "generativelanguage.googleapis.com" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
      let numero = Self.vuelta.valor ?? 0
      Self.vuelta.valor = numero + 1
      let cuerpo = String(decoding: Self.leer(request), as: UTF8.self)
      let hacenFalta =
        numero == 0
        ? ["inlineData", "functionDeclarations", "systemInstruction", "ejemplo.eus"] : ["FIRMA", "functionResponse", "\"id\":\"c1\""]
      for trozo in hacenFalta where !cuerpo.replacingOccurrences(of: "\\/", with: "/").contains(trozo) {
        Self.fallo.valor = "vuelta \(numero): falta \(trozo)"
      }
      let json =
        numero == 0
        ? #"{"candidates":[{"content":{"role":"model","parts":[{"functionCall":{"id":"c1","name":"guardar","args":{"coleccion":"compra","titulo":"Huevos"}},"thoughtSignature":"FIRMA"}]}}]}"#
        : #"{"candidates":[{"content":{"role":"model","parts":[{"text":"Hecho, [[it:grazie]]."}]}}]}"#
      let respuesta = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
      client?.urlProtocol(self, didReceive: respuesta, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: Data(json.utf8))
      client?.urlProtocolDidFinishLoading(self)
    }

    private static func leer(_ peticion: URLRequest) -> Data {
      if let datos = peticion.httpBody { return datos }
      guard let caudal = peticion.httpBodyStream else { return Data() }
      caudal.open()
      defer { caudal.close() }
      var datos = Data()
      var trozo = [UInt8](repeating: 0, count: 65536)
      while true {
        let leidos = caudal.read(&trozo, maxLength: trozo.count)
        guard leidos > 0 else { return datos }
        datos.append(contentsOf: trozo[0..<leidos])
      }
    }
  }
#endif
