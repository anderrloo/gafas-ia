import AppIntents

/// Hace que la app aparezca en Siri, en Atajos y en el botón de acción del iPhone.
struct PreguntarIntent: AppIntent {
  static let title: LocalizedStringResource = "Preguntar a las gafas"
  static let description = IntentDescription("Escucha tu pregunta, mira por las gafas y responde.")
  static let openAppWhenRun = true

  @MainActor
  func perform() async throws -> some IntentResult {
    Asistente.compartido.preguntar()
    return .result()
  }
}

struct ComprarIntent: AppIntent {
  static let title: LocalizedStringResource = "Qué compro de esto"
  static let description = IntentDescription("Mira por las gafas y recomienda qué comprar.")
  static let openAppWhenRun = true

  @MainActor
  func perform() async throws -> some IntentResult {
    Asistente.compartido.usar(.comprar)
    return .result()
  }
}

struct AtajosGafas: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: PreguntarIntent(),
      phrases: ["Pregunta a \(.applicationName)", "Abre los ojos de \(.applicationName)"],
      shortTitle: "Preguntar", systemImageName: "eyeglasses")
    AppShortcut(
      intent: ComprarIntent(),
      phrases: ["Qué compro con \(.applicationName)"],
      shortTitle: "Qué compro", systemImageName: "cart")
  }
}
