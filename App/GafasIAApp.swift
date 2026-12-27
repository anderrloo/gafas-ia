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
      Pestanas()
        .environment(Asistente.compartido)
        .preferredColorScheme(.dark)
        #if DEBUG
          .task { if UserDefaults.standard.bool(forKey: "autoprueba") { await Asistente.compartido.autoprueba() } }
        #endif
        .onOpenURL { Asistente.compartido.gafas.recibir(url: $0) }
        .onChange(of: momento) { _, nuevo in
          if nuevo == .background { Asistente.compartido.alSalir() }
          if nuevo == .active { Asistente.compartido.alVolver() }
        }
    }
  }
}

struct Pestanas: View {
  @Environment(Asistente.self) private var asistente
  /// En GitHub se elige la pestaña al abrir, para hacer una captura de cada una.
  @State private var elegida = UserDefaults.standard.integer(forKey: "pestana")

  var body: some View {
    @Bindable var asistente = asistente
    TabView(selection: $elegida) {
      PantallaPrincipal().tabItem { Label("Preguntar", systemImage: "eyeglasses") }.tag(0)
      PantallaMisCosas().tabItem { Label("Mis cosas", systemImage: "tray.full") }.tag(1)
      PantallaIdeas(pestana: $elegida).tabItem { Label("Ideas", systemImage: "lightbulb") }.tag(2)
      PantallaAjustes().tabItem { Label("Ajustes", systemImage: "gearshape") }.tag(3)
    }
    .sheet(item: $asistente.compartir) { MenuCompartir(cosas: $0.cosas).presentationDetents([.medium, .large]) }
  }
}

struct MenuCompartir: UIViewControllerRepresentable {
  let cosas: [Any]
  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: cosas, applicationActivities: nil)
  }
  func updateUIViewController(_ controlador: UIActivityViewController, context: Context) {}
}
