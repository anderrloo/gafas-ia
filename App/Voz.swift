import AVFoundation

/// Lee las respuestas en alto. El sonido sale por las gafas cuando están conectadas por Bluetooth.
@MainActor
final class Voz {
  private let sintetizador = AVSpeechSynthesizer()

  func decir(_ texto: String, velocidad: Double) async {
    let sesion = AVAudioSession.sharedInstance()
    try? sesion.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
    try? sesion.setActive(true)
    let frase = AVSpeechUtterance(string: texto)
    frase.voice = Self.mejorVoz
    frase.rate = Float(velocidad)
    // Deja medio segundo para que el Bluetooth vuelva del micrófono y no se coma la primera palabra.
    frase.preUtteranceDelay = 0.5
    sintetizador.speak(frase)

    try? await Task.sleep(for: .milliseconds(300))
    while sintetizador.isSpeaking, !Task.isCancelled {
      try? await Task.sleep(for: .milliseconds(100))
    }
    callar()
  }

  func callar() {
    sintetizador.stopSpeaking(at: .immediate)
    // Devuelve el volumen a la música o al podcast que estuviera sonando.
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  /// La mejor voz de español de España que haya descargada en el iPhone.
  private static var mejorVoz: AVSpeechSynthesisVoice? {
    AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "es-ES" }
      .max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "es-ES")
  }
}
