import AVFoundation
import Speech

/// Escucha por el micrófono de las gafas y lo convierte en texto.
///
/// Hay dos formas de usarlo. Suelta: abre el micrófono, coge una frase y lo cierra. Seguida: lo deja
/// abierto, que es lo que permite a iOS mantener viva la app con el móvil bloqueado.
@MainActor
final class Oido {
  private var motor: AVAudioEngine?
  private let destino = Caja<SFSpeechAudioBufferRecognitionRequest>()
  private let cortado = Caja<Bool>()
  private var vigilante: (any NSObjectProtocol)?
  private var seguido = false

  private struct Escucha {
    let peticion: SFSpeechAudioBufferRecognitionRequest
    let tarea: SFSpeechRecognitionTask
    let texto: Caja<String>
    let acabado: Caja<Bool>
  }

  // MARK: Abrir y cerrar el micrófono

  func abrir(seguido: Bool) async throws {
    guard await Self.permisoDeVoz(), await AVAudioApplication.requestRecordPermission() else {
      throw ErrorIA(mensaje: "Activa el micrófono y el reconocimiento de voz en los Ajustes del iPhone.")
    }
    cerrarMotor()
    self.seguido = seguido
    let sesion = AVAudioSession.sharedInstance()
    do {
      try sesion.setCategory(
        .playAndRecord, mode: .default, options: [.allowBluetoothHFP, .allowBluetoothA2DP, .defaultToSpeaker])
      try sesion.setActive(true)
      Self.preferirGafas(en: sesion)
      // El Bluetooth tarda un instante en pasar de música a micrófono.
      try await Task.sleep(for: .milliseconds(400))

      // Motor nuevo cada vez: el formato cambia según el micrófono conectado.
      let nuevo = AVAudioEngine()
      let formato = nuevo.inputNode.outputFormat(forBus: 0)
      guard formato.sampleRate > 0, formato.channelCount > 0 else {
        throw ErrorIA(mensaje: "No encuentro ningún micrófono.")
      }
      Self.conectar(nuevo, formato: formato, a: destino)
      motor = nuevo
      nuevo.prepare()
      try nuevo.start()
    } catch {
      cerrar()
      throw error
    }
    cortado.valor = false
    if vigilante == nil { vigilante = Self.vigilarLlamadas(sesion, cortado) }
  }

  func cerrar() {
    cerrarMotor()
    seguido = false
    if let vigilante { NotificationCenter.default.removeObserver(vigilante) }
    vigilante = nil
    // Suelta el micrófono para que las gafas dejen sitio a la cámara y vuelva la música.
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  private func cerrarMotor() {
    destino.valor = nil
    guard let motor else { return }
    motor.stop()
    motor.inputNode.removeTap(onBus: 0)
    self.motor = nil
  }

  /// Si las gafas se desconectan o cambia el sonido, iOS para el motor: se vuelve a abrir.
  private func comprobarMotor() async throws {
    if cortado.valor == true {
      throw ErrorIA(mensaje: "Una llamada u otra app ha cortado el micrófono. Actívame otra vez cuando acabes.")
    }
    if motor?.isRunning != true { try await abrir(seguido: true) }
  }

  // MARK: Escuchar

  /// Devuelve lo que has dicho cuando te callas, o "" si no se oye nada en `espera` segundos.
  func frase(
    idioma: String = "es-ES", espera: Double = 7, silencio: Double = 1.4, alOir: @escaping @MainActor (String) -> Void
  ) async throws -> String {
    let suelta = !seguido
    if suelta { try await abrir(seguido: false) } else { try await comprobarMotor() }
    defer { if suelta { cerrar() } }
    let escucha = try empezar(idioma: idioma, enElMovil: false)
    defer { terminar(escucha) }

    let inicio = Date()
    var ultimo = ""
    var ultimoCambio = Date()
    while Date().timeIntervalSince(inicio) < 45 {
      try await Task.sleep(for: .milliseconds(100))
      if cortado.valor == true { try await comprobarMotor() }
      let actual = escucha.texto.valor ?? ""
      if actual != ultimo {
        ultimo = actual
        ultimoCambio = Date()
        alOir(actual)
      }
      let callado = Date().timeIntervalSince(ultimoCambio)
      if !ultimo.isEmpty && callado > silencio { break }  // has terminado de hablar
      if ultimo.isEmpty && callado > espera { break }  // no has dicho nada
      if escucha.acabado.valor == true { break }
    }
    return ultimo
  }

  /// Espera a oír una de las claves y devuelve lo que se diga detrás en la misma frase.
  func esperarClave(_ claves: [String]) async throws -> String {
    var fallosSeguidos = 0
    while true {
      try await comprobarMotor()
      let escucha = try empezar(idioma: "es-ES", enElMovil: true)
      defer { terminar(escucha) }
      let inicio = Date()
      var ultimo = ""
      var ultimoCambio = Date()
      while Date().timeIntervalSince(inicio) < 50, escucha.acabado.valor != true {
        try await Task.sleep(for: .milliseconds(120))
        if cortado.valor == true || motor?.isRunning != true { break }
        let actual = escucha.texto.valor ?? ""
        if actual != ultimo {
          ultimo = actual
          ultimoCambio = Date()
        }
        let callado = Date().timeIntervalSince(ultimoCambio)
        for clave in claves {
          // Tras la clave se espera a que termine la pregunta.
          if callado > 1.2, let resto = Intencion.despuesDe(clave, en: ultimo) { return resto }
        }
        // Si se ha hablado de otra cosa, se empieza de cero para que el texto no crezca.
        if !ultimo.isEmpty && callado > 2 { break }
      }
      // Si el reconocedor falla nada más empezar, se espera un poco para no gastar batería en vano.
      if Date().timeIntervalSince(inicio) < 1 {
        fallosSeguidos += 1
        guard fallosSeguidos < 15 else {
          throw ErrorIA(mensaje: "El reconocimiento de voz no responde. Prueba otra vez en un rato.")
        }
        try await Task.sleep(for: .milliseconds(700))
      } else {
        fallosSeguidos = 0
      }
    }
  }

  private func empezar(idioma: String, enElMovil: Bool) throws -> Escucha {
    guard let reconocedor = SFSpeechRecognizer(locale: Locale(identifier: idioma)), reconocedor.isAvailable else {
      throw ErrorIA(mensaje: "El iPhone no puede reconocer la voz en ese idioma ahora mismo.")
    }
    let peticion = SFSpeechAudioBufferRecognitionRequest()
    peticion.shouldReportPartialResults = true
    peticion.taskHint = .dictation
    // En el propio móvil no hay límite de tiempo ni sale el audio de él mientras esperas.
    if enElMovil && reconocedor.supportsOnDeviceRecognition { peticion.requiresOnDeviceRecognition = true }
    let texto = Caja<String>()
    let acabado = Caja<Bool>()
    let tarea = Self.reconocer(peticion, con: reconocedor, texto: texto, acabado: acabado)
    destino.valor = peticion
    return Escucha(peticion: peticion, tarea: tarea, texto: texto, acabado: acabado)
  }

  private func terminar(_ escucha: Escucha) {
    if destino.valor === escucha.peticion { destino.valor = nil }
    escucha.peticion.endAudio()
    escucha.tarea.cancel()
  }

  private static func preferirGafas(en sesion: AVAudioSession) {
    let bluetooth = (sesion.availableInputs ?? []).filter { $0.portType == .bluetoothHFP }
    let gafas = bluetooth.first {
      $0.portName.localizedCaseInsensitiveContains("ray-ban") || $0.portName.localizedCaseInsensitiveContains("meta")
    }
    if let elegido = gafas ?? bluetooth.first { try? sesion.setPreferredInput(elegido) }
  }

  // Estas funciones van fuera del hilo principal porque iOS llama a sus respuestas desde otros hilos.

  nonisolated private static func permisoDeVoz() async -> Bool {
    await withCheckedContinuation { continuar in
      SFSpeechRecognizer.requestAuthorization { estado in continuar.resume(returning: estado == .authorized) }
    }
  }

  nonisolated private static func vigilarLlamadas(_ sesion: AVAudioSession, _ cortado: Caja<Bool>) -> any NSObjectProtocol {
    NotificationCenter.default.addObserver(
      forName: AVAudioSession.interruptionNotification, object: sesion, queue: nil
    ) { aviso in
      let tipo = aviso.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
      if tipo == AVAudioSession.InterruptionType.began.rawValue { cortado.valor = true }
    }
  }

  nonisolated private static func conectar(
    _ motor: AVAudioEngine, formato: AVAudioFormat, a destino: Caja<SFSpeechAudioBufferRecognitionRequest>
  ) {
    motor.inputNode.installTap(onBus: 0, bufferSize: 1024, format: formato) { sonido, _ in
      destino.valor?.append(sonido)
    }
  }

  nonisolated private static func reconocer(
    _ peticion: SFSpeechAudioBufferRecognitionRequest, con reconocedor: SFSpeechRecognizer,
    texto: Caja<String>, acabado: Caja<Bool>
  ) -> SFSpeechRecognitionTask {
    reconocedor.recognitionTask(with: peticion) { resultado, error in
      if let resultado {
        let dicho = resultado.bestTranscription.formattedString
        if !dicho.isEmpty { texto.valor = dicho }
        if resultado.isFinal { acabado.valor = true }
      }
      if error != nil { acabado.valor = true }
    }
  }
}
