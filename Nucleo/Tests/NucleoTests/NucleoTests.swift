import XCTest

@testable import Nucleo

final class NucleoTests: XCTestCase {
  func testLasRutasNoNecesitanFoto() {
    XCTAssertFalse(Intencion.necesitaFoto("¿Cómo llego a la estación de tren?"))
    XCTAssertFalse(Intencion.necesitaFoto("Llévame al Artium"))
    XCTAssertTrue(Intencion.necesitaFoto("Llévame a esta dirección"))
    XCTAssertTrue(Intencion.necesitaFoto("¿Qué compro de todo esto?"))
  }

  func testLimpiaLosSimbolos() {
    XCTAssertEqual(Intencion.limpiarParaVoz(" **Coge** el `tercero` \n"), "Coge el tercero")
  }

  func testElCuerpoLlevaFotoPerfilEHistorial() throws {
    let datos = try Gemini.cuerpo(
      pregunta: "¿Cuál?", jpeg: Data([1, 2, 3]), perfil: "Soy celiaco",
      historial: [Turno(pregunta: "Hola", respuesta: "Dime")])
    let raiz = try XCTUnwrap(JSONSerialization.jsonObject(with: datos) as? [String: Any])
    let contenidos = try XCTUnwrap(raiz["contents"] as? [[String: Any]])
    XCTAssertEqual(contenidos.count, 3)
    XCTAssertEqual((contenidos[2]["parts"] as? [[String: Any]])?.count, 2)
    XCTAssertTrue(Gemini.instrucciones(perfil: "Soy celiaco").contains("Soy celiaco"))
  }

  func testLeeTextoSinElRazonamiento() throws {
    let json = #"{"candidates":[{"content":{"parts":[{"text":"pienso","thought":true},{"text":"Coge el **segundo**."}]}}]}"#
    XCTAssertEqual(try Gemini.interpretar(estado: 200, datos: Data(json.utf8)), .hablar("Coge el segundo."))
  }

  func testLeeUnaRuta() throws {
    let json =
      #"{"candidates":[{"content":{"parts":[{"functionCall":{"name":"abrir_ruta","args":{"destino":"Artium, Vitoria","modo":"coche"}}}]}}]}"#
    XCTAssertEqual(
      try Gemini.interpretar(estado: 200, datos: Data(json.utf8)), .ruta(destino: "Artium, Vitoria", modo: .coche))
  }

  func testExplicaLosErrores() {
    XCTAssertThrowsError(try Gemini.interpretar(estado: 429, datos: Data())) { error in
      XCTAssertTrue(error.localizedDescription.contains("tope gratis"))
    }
    let clave = #"{"error":{"message":"API key not valid. Please pass a valid API key."}}"#
    XCTAssertThrowsError(try Gemini.interpretar(estado: 400, datos: Data(clave.utf8))) { error in
      XCTAssertTrue(error.localizedDescription.contains("no es válida"))
    }
    XCTAssertThrowsError(try Gemini.interpretar(estado: 200, datos: Data("{}".utf8)))
  }

  func testDireccionesDeMapas() throws {
    let google = try XCTUnwrap(Rutas.url(destino: "Plaza España, Vitoria", modo: .andando, google: true)).absoluteString
    XCTAssertTrue(google.contains("travelmode=walking") && google.contains("dir_action=navigate"))
    XCTAssertFalse(google.contains(" "))
    let apple = try XCTUnwrap(Rutas.url(destino: "Artium", modo: .transporte, google: false)).absoluteString
    XCTAssertEqual(apple, "https://maps.apple.com/?daddr=Artium&dirflg=r")
  }
}
