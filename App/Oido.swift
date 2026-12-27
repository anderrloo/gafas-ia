import AVFoundation
import Speech

/// Escucha la pregunta por el micrófono de las gafas y la convierte en texto.
@MainActor
final class Oido {
  /// Devuelve lo que has dicho cuando te callas, o "" si no se oye nada.
  func escuchar(alOir: @escaping @MainActor (String) -> Void) async throws -> String {
    guard await Self.permisoDeVoz(), await AVAudioApplication.requestRecordPermission() else {
      throw ErrorIA(mensaje: "Activa el micrófono y el reconocimiento de voz en los Ajustes del iPhone.")
    }
    guard let reconocedor = SFSpeechRecognizer(locale: Locale(identifier: "es-ES")), reconocedor.isAvailable else {
      throw ErrorIA(mensaje: "El reconocimiento de voz no está disponible ahora mismo.")
    }

    let sesion = AVAudioSession.sharedInstance()
    try sesion.setCategory(
      .playAndRecord, mode: .default, options: [.allowBluetoothHFP, .allowBluetoothA2DP, .defaultToSpeaker])
    try sesion.setActive(true)
    Self.preferirGafas(en: sesion)
    // El Bluetooth tarda un instante en pasar de música a micrófono.
    try await Task.sleep(for: .milliseconds(400))

    let peticion = SFSpeechAudioBufferRecognitionRequest()
    peticion.shouldReportPartialResults = true
    peticion.taskHint = .dictation

    // Motor nuevo cada vez: el formato cambia según el micrófono conectado.
    let motor = AVAudioEngine()
    let formato = motor.inputNode.outputFormat(forBus: 0)
    guard formato.sampleRate > 0, formato.channelCount > 0 else {
      throw ErrorIA(mensaje: "No encuentro ningún micrófono.")
    }
    Self.conectar(motor, formato: formato, a: peticion)
    let oido = Caja<String>()
    let acabado = Caja<Bool>()
    let tarea = Self.reconocer(peticion, con: reconocedor, texto: oido, acabado: acabado)
    defer {
      motor.stop()
      motor.inputNode.removeTap(onBus: 0)
      peticion.endAudio()
      tarea.cancel()
      // Suelta el micrófono para que las gafas dejen sitio a la cámara.
      try? sesion.setActive(false, options: .notifyOthersOnDeactivation)
    }
    motor.prepare()
    try motor.start()

    let inicio = Date()
    var ultimo = ""
    var ultimoCambio = Date()
    while Date().timeIntervalSince(inicio) < 20 {
      try await Task.sleep(for: .milliseconds(100))
      let actual = oido.valor ?? ""
      if actual != ultimo {
        ultimo = actual
        ultimoCambio = Date()
        alOir(actual)
      }
      let silencio = Date().timeIntervalSince(ultimoCambio)
      if !ultimo.isEmpty && silencio > 1.4 { break }  // has terminado de hablar
      if ultimo.isEmpty && silencio > 7 { break }  // no has dicho nada
      if acabado.valor == true { break }
    }
    return ultimo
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

  nonisolated private static func conectar(
    _ motor: AVAudioEngine, formato: AVAudioFormat, a peticion: SFSpeechAudioBufferRecognitionRequest
  ) {
    motor.inputNode.installTap(onBus: 0, bufferSize: 1024, format: formato) { sonido, _ in peticion.append(sonido) }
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
