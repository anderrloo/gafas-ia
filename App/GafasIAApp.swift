import MWDATCore
import SwiftUI

@main
struct GafasIAApp: App {
  @Environment(\.scenePhase) private var momento

  init() {
    // Hay que arrancar el SDK de Meta antes que nada.
    do {
      try Wearables.configure()
    } catch {
      Asistente.compartido.error = "El SDK de Meta no ha arrancado: \(error.localizedDescription)"
    }
  }

  var body: some Scene {
    WindowGroup {
      PantallaPrincipal()
        .environment(Asistente.compartido)
        .preferredColorScheme(.dark)
        .onOpenURL { Asistente.compartido.gafas.recibir(url: $0) }
        .onChange(of: momento) { _, nuevo in
          if nuevo == .background { Asistente.compartido.alSalir() }
        }
    }
  }
}
