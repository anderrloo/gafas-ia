import AudioToolbox
import Observation
import UIKit

/// Une todas las piezas: escuchar, mirar, preguntar a la IA y responder.
@Observable
@MainActor
final class Asistente {
  static let compartido = Asistente()

  enum Fase { case quieto, escuchando, mirando, pensando, hablando }

  /// Botones que preguntan sin tener que hablar.
  enum Atajo: String, CaseIterable, Identifiable {
    case comprar = "¿Qué compro?"
    case leer = "Léemelo"
    case traducir = "Traduce"
    case explicar = "¿Qué es esto?"

    var id: String { rawValue }
    var icono: String {
      switch self {
      case .comprar: return "cart"
      case .leer: return "text.viewfinder"
      case .traducir: return "character.bubble"
      case .explicar: return "questionmark.circle"
      }
    }
    var pregunta: String {
      switch self {
      case .comprar:
        return "¿Qué me conviene comprar de lo que ves? Compara los precios y formatos que se lean y elige uno."
      case .leer: return "Lee en voz alta el texto que ves. Si es largo, resume lo importante."
      case .traducir: return "Traduce al español el texto que ves."
      case .explicar: return "¿Qué es esto y para qué sirve, o cómo se usa?"
      }
    }
  }

  let gafas = CamaraGafas()
  private(set) var fase = Fase.quieto
  private(set) var pregunta = ""
  private(set) var respuesta = ""
  private(set) var foto: UIImage?
  private(set) var tieneClave = Llavero.clave != nil
  var error: String?

  var perfil: String { didSet { guardar(perfil, "perfil") } }
  var modelo: ModeloGemini { didSet { guardar(modelo.rawValue, "modelo") } }
  var velocidad: Double { didSet { guardar(velocidad, "velocidad") } }
  var usarGoogleMaps: Bool { didSet { guardar(usarGoogleMaps, "googleMaps") } }

  @ObservationIgnored private let oido = Oido()
  @ObservationIgnored private let voz = Voz()
  @ObservationIgnored private var historial: [Turno] = []
  @ObservationIgnored private var trabajo: Task<Void, Never>?

  private init() {
    let datos = UserDefaults.standard
    perfil = datos.string(forKey: "perfil") ?? ""
    modelo = datos.string(forKey: "modelo").flatMap { ModeloGemini(rawValue: $0) } ?? .rapido
    velocidad = datos.object(forKey: "velocidad") as? Double ?? 0.52
    usarGoogleMaps = datos.object(forKey: "googleMaps") as? Bool ?? true
    if datos.bool(forKey: "demo") {  // solo para la captura de prueba en GitHub
      pregunta = "¿Qué compro de todo esto?"
      respuesta = "Coge el segundo yogur: es el que menos azúcar tiene de los que se leen y sale a menos por kilo."
    }
  }

  private func guardar(_ valor: Any, _ nombre: String) { UserDefaults.standard.set(valor, forKey: nombre) }

  func guardarClave(_ clave: String) {
    let limpia = clave.trimmingCharacters(in: .whitespacesAndNewlines)
    if !Llavero.guardar(limpia.isEmpty ? nil : limpia) { error = "No he podido guardar la clave." }
    tieneClave = Llavero.clave != nil
  }

  // MARK: Preguntar

  /// Escucha tu voz, saca la foto si hace falta y contesta.
  func preguntar() {
    lanzar {
      self.fase = .escuchando
      AudioServicesPlaySystemSound(1113)
      let dicho = try await self.oido.escuchar { self.pregunta = $0 }
      guard !dicho.isEmpty else { throw ErrorIA(mensaje: "No te he oído. Prueba otra vez.") }
      self.pregunta = dicho
      if Intencion.necesitaFoto(dicho) { try await self.mirar() }
      try await self.contestar(dicho, conFoto: Intencion.necesitaFoto(dicho))
    }
  }

  /// Usa una pregunta ya escrita. Con `imagen` se prueba la IA sin las gafas.
  func usar(_ atajo: Atajo, imagen: UIImage? = nil) {
    lanzar {
      self.pregunta = atajo.rawValue
      if let imagen { self.foto = imagen } else { try await self.mirar() }
      try await self.contestar(atajo.pregunta, conFoto: true)
    }
  }

  func parar() {
    trabajo?.cancel()
    voz.callar()
  }

  /// Al salir de la app sin nada en marcha se suelta la conexión, para no gastar batería de las gafas.
  func alSalir() {
    if fase == .quieto { gafas.cerrarSesion() }
  }

  private func lanzar(_ pasos: @escaping @MainActor () async throws -> Void) {
    guard fase == .quieto else { return }
    guard tieneClave else {
      error = "Falta la clave de Gemini. Ponla en Ajustes."
      return
    }
    error = nil
    gafas.aviso = nil
    pregunta = ""
    respuesta = ""
    foto = nil
    fase = .mirando
    trabajo = Task {
      do {
        // Si vienes de Siri o del botón de acción, la app puede estar aún abriéndose.
        _ = try await esperar(segundos: 4) { UIApplication.shared.applicationState == .active }
        try await pasos()
      } catch {
        if !Task.isCancelled {
          self.error = error.localizedDescription
          fase = .hablando
          await voz.decir(error.localizedDescription, velocidad: velocidad)
        }
      }
      fase = .quieto
    }
  }

  private func mirar() async throws {
    fase = .mirando
    foto = try await gafas.sacarFoto()
  }

  private func contestar(_ texto: String, conFoto: Bool) async throws {
    fase = .pensando
    guard let clave = Llavero.clave else { throw ErrorIA(mensaje: "Falta la clave de Gemini. Ponla en Ajustes.") }
    var peticion = URLRequest(url: Gemini.url(modelo: modelo), timeoutInterval: 45)
    peticion.httpMethod = "POST"
    peticion.setValue("application/json", forHTTPHeaderField: "Content-Type")
    peticion.setValue(clave, forHTTPHeaderField: "x-goog-api-key")
    peticion.httpBody = try Gemini.cuerpo(
      pregunta: texto, jpeg: conFoto ? foto?.jpegParaEnviar() : nil, perfil: perfil, historial: historial)

    let (datos, contestacion) = try await URLSession.shared.data(for: peticion)
    let estado = (contestacion as? HTTPURLResponse)?.statusCode ?? 0
    try Task.checkCancellation()

    switch try Gemini.interpretar(estado: estado, datos: datos) {
    case .hablar(let frase):
      respuesta = frase
      recordar(texto, frase)
      fase = .hablando
      await voz.decir(frase, velocidad: velocidad)
    case .ruta(let destino, let modo):
      let frase = "Abro la ruta a \(destino)."
      respuesta = frase
      recordar(texto, frase)
      fase = .hablando
      await voz.decir(frase, velocidad: velocidad)
      try Task.checkCancellation()
      await abrirRuta(a: destino, modo: modo)
    }
  }

  /// Recuerda las tres últimas preguntas, para poder decir "¿y el más barato?".
  private func recordar(_ pregunta: String, _ respuesta: String) {
    historial.append(Turno(pregunta: pregunta, respuesta: respuesta))
    historial = Array(historial.suffix(3))
  }

  private func abrirRuta(a destino: String, modo: ModoRuta) async {
    let app = UIApplication.shared
    let hayGoogle = URL(string: "comgooglemaps://").map { app.canOpenURL($0) } ?? false
    guard let url = Rutas.url(destino: destino, modo: modo, google: usarGoogleMaps && hayGoogle) else { return }
    if await !app.open(url) { error = "No he podido abrir el mapa." }
  }
}

extension UIImage {
  /// Reduce la foto antes de enviarla: se sube antes y los textos se siguen leyendo.
  func jpegParaEnviar(ladoMaximo: CGFloat = 1600) -> Data? {
    let lado = max(size.width, size.height)
    guard lado > 0 else { return nil }
    let escala = min(1, ladoMaximo / lado)
    let nuevo = CGSize(width: size.width * escala, height: size.height * escala)
    let formato = UIGraphicsImageRendererFormat()
    formato.scale = 1
    return UIGraphicsImageRenderer(size: nuevo, format: formato).jpegData(withCompressionQuality: 0.85) { _ in
      draw(in: CGRect(origin: .zero, size: nuevo))
    }
  }
}
