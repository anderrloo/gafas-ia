import MWDATCore
import PhotosUI
import SwiftUI

struct PantallaPrincipal: View {
  @Environment(Asistente.self) private var asistente
  @State private var verAjustes = false
  @State private var fotoElegida: PhotosPickerItem?

  var body: some View {
    NavigationStack {
      VStack(spacing: 16) {
        estadoGafas
        ScrollView { conversacion }
        atajos
        botonPrincipal
      }
      .padding()
      .navigationTitle("Gafas IA")
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          PhotosPicker(selection: $fotoElegida, matching: .images) { Image(systemName: "photo") }
            .accessibilityLabel("Probar con una foto")
            .disabled(asistente.fase != .quieto)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button { verAjustes = true } label: { Image(systemName: "gearshape") }
            .accessibilityLabel("Ajustes")
        }
      }
      .sheet(isPresented: $verAjustes) { PantallaAjustes() }
      .onChange(of: fotoElegida) { _, elegida in
        guard let elegida else { return }
        fotoElegida = nil
        Task {
          if let datos = try? await elegida.loadTransferable(type: Data.self), let imagen = UIImage(data: datos) {
            asistente.usar(.explicar, imagen: imagen)
          } else {
            asistente.error = "No he podido abrir esa foto."
          }
        }
      }
    }
  }

  private var estadoGafas: some View {
    let vinculadas = asistente.gafas.registro == .registered
    let texto =
      !vinculadas ? "Vincula las gafas en Ajustes" : asistente.gafas.hayGafas ? "Gafas conectadas" : "Ponte las gafas"
    return HStack(spacing: 8) {
      Circle().fill(vinculadas && asistente.gafas.hayGafas ? .green : .orange).frame(width: 8, height: 8)
      Text(texto).font(.subheadline).foregroundStyle(.secondary)
      Spacer()
    }
  }

  @ViewBuilder private var conversacion: some View {
    VStack(alignment: .leading, spacing: 14) {
      if let foto = asistente.foto {
        Image(uiImage: foto).resizable().scaledToFit().frame(maxHeight: 280)
          .clipShape(RoundedRectangle(cornerRadius: 16))
          .frame(maxWidth: .infinity)
      }
      if !asistente.pregunta.isEmpty {
        Text(asistente.pregunta).font(.headline).foregroundStyle(.secondary)
      }
      if !asistente.respuesta.isEmpty {
        Text(asistente.respuesta).font(.title3).textSelection(.enabled)
      }
      if let error = asistente.error ?? asistente.gafas.aviso ?? asistente.gafas.falloDelSDK {
        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
      }
      if asistente.pregunta.isEmpty && asistente.respuesta.isEmpty && asistente.error == nil {
        Text("Pulsa Preguntar y di, por ejemplo: «¿qué compro de esto?», «¿qué pone ahí?» o «llévame a la estación».")
          .foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var atajos: some View {
    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
      ForEach(Asistente.Atajo.allCases) { atajo in
        Button { asistente.usar(atajo) } label: {
          Label(atajo.rawValue, systemImage: atajo.icono).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
        .tint(.cyan)
      }
    }
    .disabled(asistente.fase != .quieto)
  }

  private var botonPrincipal: some View {
    Button {
      if asistente.fase == .quieto { asistente.preguntar() } else { asistente.parar() }
    } label: {
      Label(textoBoton, systemImage: asistente.fase == .quieto ? "mic.fill" : "stop.fill")
        .font(.title2.bold()).frame(maxWidth: .infinity).padding(.vertical, 14)
    }
    .buttonStyle(.borderedProminent)
    .tint(asistente.fase == .quieto ? .blue : .red)
    .sensoryFeedback(.impact, trigger: asistente.fase)
  }

  private var textoBoton: String {
    switch asistente.fase {
    case .quieto: return "Preguntar"
    case .escuchando: return "Te escucho…"
    case .mirando: return "Mirando…"
    case .pensando: return "Pensando…"
    case .hablando: return "Parar"
    }
  }
}
