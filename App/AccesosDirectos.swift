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

struct ManosLibresIntent: AppIntent {
  static let title: LocalizedStringResource = "Activar manos libres"
  static let description = IntentDescription("Deja las gafas escuchando la palabra de activación.")
  static let openAppWhenRun = true

  @MainActor
  func perform() async throws -> some IntentResult {
    Asistente.compartido.manosLibres()
    return .result()
  }
}

struct ComprarIntent: AppIntent {
  static let title: LocalizedStringResource = "Qué compro de esto"
  static let description = IntentDescription("Mira por las gafas y recomienda qué comprar.")
  static let openAppWhenRun = true

  @MainActor
  func perform() async throws -> some IntentResult {
    Asistente.compartido.modo = .super
    Asistente.compartido.usar("¿Qué me conviene comprar de lo que ves? Compara lo que se lea y elige uno.", conFoto: true)
    return .result()
  }
}

struct BuenosDiasIntent: AppIntent {
  static let title: LocalizedStringResource = "Resumen de la mañana"
  static let description = IntentDescription("Agenda, tiempo, tarjetas pendientes y lista de la compra.")
  static let openAppWhenRun = true

  @MainActor
  func perform() async throws -> some IntentResult {
    Asistente.compartido.usar("Dame el resumen de la mañana.", conFoto: false)
    return .result()
  }
}

struct AntesDeSalirIntent: AppIntent {
  static let title: LocalizedStringResource = "Antes de salir de casa"
  static let description = IntentDescription("Repasa tu lista antes de salir.")
  static let openAppWhenRun = true

  @MainActor
  func perform() async throws -> some IntentResult {
    Asistente.compartido.usar("Repasa conmigo la lista de antes de salir de casa.", conFoto: false)
    return .result()
  }
}

struct AtajosGafas: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: PreguntarIntent(), phrases: ["Pregunta a \(.applicationName)", "Abre los ojos de \(.applicationName)"],
      shortTitle: "Preguntar", systemImageName: "eyeglasses")
    AppShortcut(
      intent: ManosLibresIntent(), phrases: ["Activa \(.applicationName)", "Manos libres con \(.applicationName)"],
      shortTitle: "Manos libres", systemImageName: "ear")
    AppShortcut(
      intent: ComprarIntent(), phrases: ["Qué compro con \(.applicationName)"], shortTitle: "Qué compro",
      systemImageName: "cart")
    AppShortcut(
      intent: BuenosDiasIntent(), phrases: ["Buenos días \(.applicationName)"], shortTitle: "Buenos días",
      systemImageName: "sun.max")
    AppShortcut(
      intent: AntesDeSalirIntent(), phrases: ["Salgo de casa con \(.applicationName)"], shortTitle: "Antes de salir",
      systemImageName: "door.left.hand.open")
  }
}
