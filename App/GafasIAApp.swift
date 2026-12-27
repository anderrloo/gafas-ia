import SwiftUI

@main
struct GafasIAApp: App {
  @Environment(\.scenePhase) private var momento

  init() {
    // Crear el asistente arranca también el SDK de Meta. Se hace nada más abrir la app
    // para que esté listo cuando Meta AI nos devuelva un enlace.
    _ = Asistente.compartido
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
