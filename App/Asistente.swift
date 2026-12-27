import Observation
import UIKit

/// Une todas las piezas: escuchar, mirar, preguntar a la IA, usar herramientas y responder.
@Observable
@MainActor
final class Asistente {
  static let compartido = Asistente()

  enum Fase { case quieto, esperando, escuchando, mirando, pensando, hablando }
  /// `conversacion`: sigue escuchando después de contestar. `manosLibres`: espera a la palabra de activación.
  enum Escucha { case no, conversacion, manosLibres }

  struct Compartible: Identifiable {
    let id = UUID()
    let cosas: [Any]
  }

  let gafas = CamaraGafas()
  let almacen = Almacen()
  @ObservationIgnored let agenda = Agenda()
  @ObservationIgnored let lugares = Lugares()
  @ObservationIgnored let oido = Oido()
  @ObservationIgnored let voz = Voz()

  // MARK: Lo que se ve en pantalla

  private(set) var fase = Fase.quieto
  private(set) var escucha = Escucha.no
  private(set) var pregunta = ""
  private(set) var respuesta = ""
  private(set) var tieneClave = Llavero.clave != nil
  private(set) var usoDeHoy = 0
  var error: String?
  var compartir: Compartible?
  /// Las últimas fotos de esta sesión; la última es la que se enseña.
  private(set) var fotos: [UIImage] = []
  @ObservationIgnored private(set) var codigos: [String] = []
  @ObservationIgnored private var horaDeLaFoto = Date.distantPast
  /// Pasado un minuto y medio ya no vale como "lo que estoy viendo".
  var hayFotoReciente: Bool { !fotos.isEmpty && horaDeLaFoto.timeIntervalSinceNow > -90 }

  // MARK: Ajustes

  var modo: Modo {
    didSet {
      guardar(modo.rawValue, "modo")
      if modo != oldValue { historial = [] }
    }
  }
  var perfil: String { didSet { guardar(perfil, "perfil") } }
  var personalidad: Personalidad { didSet { guardar(personalidad.rawValue, "personalidad") } }
  var modelo: ModeloGemini { didSet { guardar(modelo.rawValue, "modelo") } }
  var idioma: Idioma { didSet { guardar(idioma.rawValue, "idioma") } }
  var claveDeVoz: String { didSet { guardar(claveDeVoz, "claveDeVoz") } }
  var vozElegida: String { didSet { guardar(vozElegida, "voz") } }
  var velocidad: Double { didSet { guardar(velocidad, "velocidad") } }
  var usarGoogleMaps: Bool { didSet { guardar(usarGoogleMaps, "googleMaps") } }
  var botonesPropios: [String] { didSet { guardar(botonesPropios, "botones") } }

  // MARK: Estado interno

  @ObservationIgnored private var historial: [Turno] = []
  @ObservationIgnored private var trabajo: Task<Void, Never>?
  @ObservationIgnored private var hablaLaOtraPersona = false
  @ObservationIgnored private var abrirDespues: URL?
  @ObservationIgnored var autobuses: Autobuses?

  private init() {
    let datos = UserDefaults.standard
    func leer<T: RawRepresentable>(_ nombre: String, _ otro: T) -> T where T.RawValue == String {
      datos.string(forKey: nombre).flatMap { T(rawValue: $0) } ?? otro
    }
    modo = leer("modo", Modo.general)
    perfil = datos.string(forKey: "perfil") ?? ""
    personalidad = leer("personalidad", Personalidad.normal)
    modelo = leer("modelo", ModeloGemini.rapido)
    idioma = leer("idioma", Idioma.italiano)
    claveDeVoz = datos.string(forKey: "claveDeVoz") ?? "oye gafas"
    vozElegida = datos.string(forKey: "voz") ?? ""
    velocidad = datos.object(forKey: "velocidad") as? Double ?? 0.52
    usarGoogleMaps = datos.object(forKey: "googleMaps") as? Bool ?? true
    botonesPropios = datos.stringArray(forKey: "botones") ?? []
    usoDeHoy = datos.string(forKey: "usoDia") == Self.hoy ? datos.integer(forKey: "uso") : 0
    if datos.bool(forKey: "demo") {  // solo para la captura de prueba en GitHub
      pregunta = "¿Qué compro de todo esto?"
      respuesta = "Coge el segundo yogur: es el que menos azúcar tiene de los que se leen y sale a menos por kilo."
    }
  }

  private static var hoy: String { String(Fechas.texto(Date()).prefix(10)) }
  private func guardar(_ valor: Any, _ nombre: String) { UserDefaults.standard.set(valor, forKey: nombre) }

  func guardarClave(_ clave: String) {
    let limpia = clave.trimmingCharacters(in: .whitespacesAndNewlines)
    if !Llavero.guardar(limpia.isEmpty ? nil : limpia) { error = "No he podido guardar la clave." }
    tieneClave = Llavero.clave != nil
  }

  // MARK: Formas de empezar

  /// Una pregunta suelta por voz.
  func preguntar(otraPersona: Bool = false) {
    lanzar {
      self.hablaLaOtraPersona = otraPersona
      let dicho = try await self.escucharFrase(espera: 7)
      guard !dicho.isEmpty else { throw ErrorIA(mensaje: "No te he oído. Prueba otra vez.") }
      _ = try await self.atender(dicho)
    }
  }

  /// Una pregunta ya escrita o de un botón. Con `imagen` se prueba sin las gafas.
  func usar(_ texto: String, conFoto: Bool? = nil, imagen: UIImage? = nil) {
    lanzar {
      self.pregunta = texto
      if let imagen { await self.anadirFoto(imagen) }
      _ = try await self.atender(texto, conFoto: imagen != nil ? true : conFoto, fotoLista: imagen != nil)
    }
  }

  /// Sigue escuchando después de cada respuesta, hasta que digas "adiós" o te calles un rato.
  func conversar() {
    lanzar {
      self.escucha = .conversacion
      try await self.oido.abrir(seguido: true)
      try await self.charla(silencios: 2, espera: 12)
    }
  }

  /// Espera a la palabra de activación, también con el móvil bloqueado.
  func manosLibres() {
    lanzar {
      self.escucha = .manosLibres
      try await self.oido.abrir(seguido: true)
      await self.decir("Manos libres. Di \(self.claveDeVoz) cuando me necesites.")
      while !Task.isCancelled {
        self.fase = .esperando
        let resto = try await self.oido.esperarClave([self.claveDeVoz])
        try Task.checkCancellation()
        do {
          if Intencion.normalizar(resto).count > 2 {
            self.pregunta = resto
            guard try await self.atender(resto) else { continue }
          }
          try await self.charla(silencios: 1, espera: 6)
        } catch let error as ErrorIA {
          // Un fallo suelto se dice y se sigue escuchando.
          self.error = error.mensaje
          await self.decir(error.mensaje)
        }
      }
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

  func alVolver() {
    if let url = abrirDespues {
      abrirDespues = nil
      Task { await abrir(url) }
    }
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
    fase = .pensando
    trabajo = Task {
      do {
        // Si vienes de Siri o del botón de acción, la app puede estar aún abriéndose.
        _ = try await esperar(segundos: 4) { UIApplication.shared.applicationState == .active }
        try await pasos()
      } catch {
        if !Task.isCancelled {
          self.error = error.localizedDescription
          await decir(error.localizedDescription)
        }
      }
      oido.cerrar()
      escucha = .no
      fase = .quieto
    }
  }

  // MARK: Conversación

  private func charla(silencios: Int, espera: Double) async throws {
    var callado = 0
    while callado < silencios {
      try Task.checkCancellation()
      let dicho = try await escucharFrase(espera: espera)
      guard !dicho.isEmpty else {
        callado += 1
        continue
      }
      callado = 0
      guard try await atender(dicho) else { return }
      // Con el intérprete, después de una persona habla la otra.
      if modo == .interprete { hablaLaOtraPersona.toggle() }
    }
  }

  private func escucharFrase(espera: Double) async throws -> String {
    fase = .escuchando
    pregunta = ""
    let otro = modo == .interprete ? hablaLaOtraPersona : modo == .idiomas && !historial.isEmpty
    if escucha != .no { voz.avisar() }
    // Estudiando se deja más tiempo para pensar en mitad de la frase.
    let dicho = try await oido.frase(
      idioma: otro ? idioma.rawValue : "es-ES", espera: modo == .estudio ? espera * 2 : espera,
      silencio: modo == .estudio ? 2.2 : 1.4
    ) { self.pregunta = $0 }
    pregunta = dicho
    return dicho
  }

  /// Contesta a una frase. Devuelve false si te has despedido.
  private func atender(_ texto: String, conFoto: Bool? = nil, fotoLista: Bool = false) async throws -> Bool {
    if modo != .interprete, let orden = Intencion.ordenLocal(texto) {
      switch orden {
      case .repetir: await decir(respuesta.isEmpty ? historial.last?.respuesta ?? "No hay nada que repetir." : respuesta)
      case .masDespacio, .masRapido:
        ajustarVoz(orden == .masDespacio ? "mas_lenta" : "mas_rapida")
        await decir("Así va mejor.")
      case .parar: break
      case .adios:
        await decir("Hasta luego.")
        return false
      }
      return true
    }

    let mirarAntes = modo != .interprete && (conFoto ?? Intencion.necesitaFoto(texto))
    if mirarAntes && !fotoLista { try await mirar() }
    let (hablado, enPantalla) = try await contestar(texto, conFoto: mirarAntes)
    try Task.checkCancellation()
    respuesta = Pronunciacion.paraPantalla(enPantalla)
    historial.append(Turno(pregunta: texto, respuesta: String(enPantalla.prefix(1500))))
    historial = Array(historial.suffix(modo == .estudio ? 16 : 8))
    if modo != .interprete {
      almacen.anadir(Registro(coleccion: .conversaciones, titulo: texto, detalle: respuesta))
    }
    await decir(hablado)
    try Task.checkCancellation()
    return true
  }

  func decir(_ texto: String) async {
    fase = .hablando
    let seguida = escucha != .no
    var vigia: Task<Void, Never>?
    if seguida {
      // Si la palabra sale en la propia respuesta no se vigila: el micrófono la oiría y se cortaría sola.
      let dicho = Intencion.normalizar(texto)
      let claves = ["para", "calla", "silencio", claveDeVoz].filter { !dicho.contains(Intencion.normalizar($0)) }
      vigia = Task {
        if (try? await oido.esperarClave(claves)) != nil, !Task.isCancelled { voz.callar() }
      }
    }
    await voz.decir(texto, velocidad: velocidad, vozElegida: vozElegida, mantener: seguida)
    vigia?.cancel()
    await vigia?.value
  }

  // MARK: Fotos

  func mirar() async throws {
    let antes = fase
    fase = .mirando
    defer { fase = antes }  // también si la cámara falla
    let foto = try await gafas.sacarFoto()
    await anadirFoto(foto)
  }

  func anadirFoto(_ foto: UIImage) async {
    fotos = Array((fotos + [foto]).suffix(10))
    horaDeLaFoto = Date()
    codigos = await Escaner.codigos(en: foto)
  }

  // MARK: Preguntar a la IA

  /// La IA puede pedir herramientas; se ejecutan, se le devuelve el resultado y sigue, hasta que contesta.
  private func contestar(_ texto: String, conFoto: Bool) async throws -> (hablado: String, enPantalla: String) {
    fase = .pensando
    var contenidos = Gemini.historial(historial)
    if conFoto, let foto = fotos.last?.jpegParaEnviar() {
      contenidos.append(Gemini.mensaje(texto + textoDeCodigos, fotos: [foto]))
    } else {
      contenidos.append(Gemini.mensaje(texto))
    }

    for _ in 0..<8 {
      let vuelta = try await pedir(contenidos, herramientas: Herramienta.para(modo))
      guard !vuelta.llamadas.isEmpty else { return (vuelta.texto, vuelta.texto) }
      contenidos.append(vuelta.crudo)
      var resultados: [(Llamada, [String: Any])] = []
      var nuevas: [UIImage] = []
      for llamada in vuelta.llamadas {
        try Task.checkCancellation()
        switch await ejecutar(llamada) {
        case .datos(let datos): resultados.append((llamada, datos))
        case .foto(let foto):
          nuevas.append(foto)
          resultados.append((llamada, ["ok": true, "nota": "La foto va en el mensaje siguiente."]))
        case .leerTalCual(let hablado, let enPantalla): return (hablado, enPantalla)
        }
        fase = .pensando
      }
      contenidos.append(Gemini.resultados(resultados))
      if !nuevas.isEmpty {
        contenidos.append(
          Gemini.mensaje("Aquí tienes la foto." + textoDeCodigos, fotos: nuevas.compactMap { $0.jpegParaEnviar() }))
      }
    }
    throw ErrorIA(mensaje: "Me he liado con esa petición. Prueba a pedirlo en dos partes.")
  }

  private var textoDeCodigos: String {
    codigos.isEmpty ? "" : "\n(Códigos leídos por el móvil en la foto: \(codigos.joined(separator: "; ").prefix(600)))"
  }

  /// Una pregunta corta sobre una foto, sin historial ni herramientas.
  func consultaCorta(_ instrucciones: String, foto: UIImage) async throws -> String {
    guard let datos = foto.jpegParaEnviar(ladoMaximo: 1200) else { return "" }
    return try await pedir([Gemini.mensaje(instrucciones, fotos: [datos])], herramientas: []).texto
  }

  private func pedir(_ contenidos: [[String: Any]], herramientas: [[String: Any]]) async throws -> RespuestaModelo {
    guard let clave = Llavero.clave else { throw ErrorIA(mensaje: "Falta la clave de Gemini. Ponla en Ajustes.") }
    var peticion = URLRequest(url: Gemini.url(modelo: modelo), timeoutInterval: 60)
    peticion.httpMethod = "POST"
    peticion.setValue("application/json", forHTTPHeaderField: "Content-Type")
    peticion.setValue(clave, forHTTPHeaderField: "x-goog-api-key")
    peticion.httpBody = try Gemini.cuerpo(
      instrucciones: Instrucciones.texto(
        modo: modo, perfil: perfil, personalidad: personalidad, idioma: idioma, ahora: Date(),
        manosLibres: UIApplication.shared.applicationState != .active),
      contenidos: contenidos, herramientas: herramientas)

    for intento in 0..<2 {
      let datos: Data
      let contestacion: URLResponse
      do {
        (datos, contestacion) = try await URLSession.shared.data(for: peticion)
      } catch let fallo as URLError where fallo.code != .cancelled {
        throw ErrorIA(mensaje: "No hay buena conexión a internet.")
      }
      try Task.checkCancellation()
      contarUso()
      let estado = (contestacion as? HTTPURLResponse)?.statusCode ?? 0
      // Gemini se satura a ratos: se prueba una segunda vez antes de rendirse.
      if estado >= 500 && intento == 0 {
        try await Task.sleep(for: .seconds(1.5))
        continue
      }
      return try Gemini.interpretar(estado: estado, datos: datos)
    }
    throw ErrorIA(mensaje: "Gemini está saturado ahora mismo. Prueba en un momento.")
  }

  private func contarUso() {
    usoDeHoy = UserDefaults.standard.string(forKey: "usoDia") == Self.hoy ? usoDeHoy + 1 : 1
    guardar(Self.hoy, "usoDia")
    guardar(usoDeHoy, "uso")
  }

  // MARK: Acciones que comparten las herramientas

  func ajustarVoz(_ como: String) {
    switch como {
    case "mas_lenta": velocidad = max(0.35, velocidad - 0.05)
    case "mas_rapida": velocidad = min(0.65, velocidad + 0.05)
    default: velocidad = 0.52
    }
  }

  /// Abre otra app. Con el móvil bloqueado iOS no deja, así que se guarda para cuando lo desbloquees.
  @discardableResult
  func abrir(_ url: URL) async -> [String: Any] {
    guard UIApplication.shared.applicationState == .active else {
      abrirDespues = url
      return ["ok": true, "nota": "El móvil está bloqueado: se abrirá al desbloquearlo y volver a la app. Dilo."]
    }
    return await UIApplication.shared.open(url) ? ["ok": true] : ["error": "No se ha podido abrir."]
  }
}
