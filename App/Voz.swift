import AVFoundation

/// Lee las respuestas en alto. El sonido sale por las gafas cuando están conectadas por Bluetooth.
@MainActor
final class Voz {
  private let sintetizador = AVSpeechSynthesizer()
  private var pitido: AVAudioPlayer?

  /// `mantener`: en manos libres el micrófono sigue abierto, así que no se toca el sonido del iPhone.
  func decir(_ texto: String, velocidad: Double, vozElegida: String?, mantener: Bool) async {
    let sesion = AVAudioSession.sharedInstance()
    if !mantener {
      try? sesion.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
      try? sesion.setActive(true)
    }
    for (indice, trozo) in Pronunciacion.trozos(texto).enumerated() {
      let frase = AVSpeechUtterance(string: trozo.texto)
      frase.voice = Self.voz(trozo.idioma, elegida: vozElegida)
      frase.rate = Float(velocidad)
      // Deja medio segundo para que el Bluetooth vuelva del micrófono y no se coma la primera palabra.
      frase.preUtteranceDelay = indice == 0 && !mantener ? 0.5 : 0
      sintetizador.speak(frase)
    }
    try? await Task.sleep(for: .milliseconds(300))
    while sintetizador.isSpeaking, !Task.isCancelled {
      try? await Task.sleep(for: .milliseconds(100))
    }
    sintetizador.stopSpeaking(at: .immediate)
    // Devuelve el volumen a la música o al podcast que estuviera sonando.
    if !mantener { try? sesion.setActive(false, options: .notifyOthersOnDeactivation) }
  }

  func callar() { sintetizador.stopSpeaking(at: .immediate) }

  /// Un tono corto para saber que te está escuchando sin mirar la pantalla.
  func avisar() {
    pitido = try? AVAudioPlayer(data: Self.tono)
    pitido?.play()
  }

  static func disponibles(_ idioma: String) -> [AVSpeechSynthesisVoice] {
    AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(idioma) }
      .sorted { ($0.quality.rawValue, $1.name) > ($1.quality.rawValue, $0.name) }
  }

  private static func voz(_ idioma: String, elegida: String?) -> AVSpeechSynthesisVoice? {
    if idioma == "es", let elegida, let voz = AVSpeechSynthesisVoice(identifier: elegida) { return voz }
    let todas = disponibles(idioma)
    let preferida = idioma == "es" ? todas.first { $0.language == "es-ES" } : nil
    return preferida ?? todas.first ?? AVSpeechSynthesisVoice(language: "es-ES")
  }

  /// Archivo de sonido WAV creado a mano: 0,15 segundos a 880 hercios.
  private static let tono: Data = {
    let muestras = (0..<2400).map { indice -> Int16 in
      let borde = min(1, Double(min(indice, 2400 - indice)) / 300)
      return Int16(sin(Double(indice) * 2 * .pi * 880 / 16000) * 9000 * borde)
    }
    var datos = Data()
    func n4(_ valor: UInt32) { withUnsafeBytes(of: valor.littleEndian) { datos.append(contentsOf: $0) } }
    func n2(_ valor: UInt16) { withUnsafeBytes(of: valor.littleEndian) { datos.append(contentsOf: $0) } }
    datos.append(Data("RIFF".utf8)); n4(UInt32(36 + muestras.count * 2)); datos.append(Data("WAVEfmt ".utf8))
    n4(16); n2(1); n2(1); n4(16000); n4(32000); n2(2); n2(16)
    datos.append(Data("data".utf8)); n4(UInt32(muestras.count * 2))
    for muestra in muestras { n2(UInt16(bitPattern: muestra)) }
    return datos
  }()
}
