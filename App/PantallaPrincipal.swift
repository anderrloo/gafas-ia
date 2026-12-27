import MWDATCore
import PhotosUI
import SwiftUI

struct PantallaPrincipal: View {
  @Environment(Asistente.self) private var asistente
  @State private var fotoElegida: PhotosPickerItem?
  @State private var escrito = ""
  @FocusState private var escribiendo: Bool

  var body: some View {
    NavigationStack {
      VStack(spacing: 12) {
        modos
        ScrollView { conversacion }.scrollDismissesKeyboard(.immediately)
        if !escribiendo { botones }
        entrada
        controles
      }
      .padding(.horizontal).padding(.bottom, 8)
      .navigationTitle("Gafas IA")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) { estadoGafas }
        ToolbarItem(placement: .topBarTrailing) {
          Text("\(asistente.usoDeHoy) hoy").font(.footnote).foregroundStyle(.secondary)
            .accessibilityLabel("\(asistente.usoDeHoy) preguntas gastadas hoy")
        }
      }
      .onChange(of: fotoElegida) { _, elegida in
        guard let elegida else { return }
        fotoElegida = nil
        let texto = escrito.isEmpty ? "¿Qué es esto y para qué sirve, o cómo se usa?" : escrito
        escrito = ""
        Task {
          if let datos = try? await elegida.loadTransferable(type: Data.self), let imagen = UIImage(data: datos) {
            asistente.usar(texto, imagen: imagen)
          } else {
            asistente.error = "No he podido abrir esa foto."
          }
        }
      }
    }
  }

  private var libre: Bool { asistente.fase == .quieto }

  private var estadoGafas: some View {
    let vinculadas = asistente.gafas.registro == .registered
    let conectadas = vinculadas && asistente.gafas.hayGafas
    return HStack(spacing: 6) {
      Image(systemName: "eyeglasses")
      Circle().fill(conectadas ? .green : .orange).frame(width: 8, height: 8)
    }
    .padding(.horizontal, 6)
    .accessibilityElement()
    .accessibilityLabel(conectadas ? "Gafas conectadas" : vinculadas ? "Ponte las gafas" : "Vincula las gafas en Ajustes")
  }

  private var modos: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 8) {
        ForEach(Modo.allCases) { modo in
          let activo = asistente.modo == modo
          Button { asistente.modo = modo } label: {
            Label(modo.nombre, systemImage: modo.icono).font(.subheadline.weight(activo ? .semibold : .regular))
              .padding(.horizontal, 12).padding(.vertical, 8)
              .background(activo ? Color.blue : Color(.secondarySystemBackground), in: Capsule())
              .foregroundStyle(activo ? .white : .primary)
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(activo ? .isSelected : [])
        }
      }
    }
    .disabled(!libre)
  }

  @ViewBuilder private var conversacion: some View {
    VStack(alignment: .leading, spacing: 14) {
      if let foto = asistente.fotos.last {
        Image(uiImage: foto).resizable().scaledToFit().frame(maxHeight: 240)
          .clipShape(RoundedRectangle(cornerRadius: 16)).frame(maxWidth: .infinity)
      }
      if !asistente.pregunta.isEmpty { Text(asistente.pregunta).font(.headline).foregroundStyle(.secondary) }
      if !asistente.respuesta.isEmpty {
        Text(asistente.respuesta).font(.title3).textSelection(.enabled)
        Button { asistente.compartir = .init(cosas: [asistente.respuesta]) } label: {
          Label("Compartir", systemImage: "square.and.arrow.up").font(.footnote)
        }
      }
      if let error = asistente.error ?? asistente.gafas.aviso ?? asistente.gafas.falloDelSDK {
        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
      }
      if asistente.pregunta.isEmpty && asistente.respuesta.isEmpty && asistente.error == nil {
        Text(ayuda).foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var ayuda: String {
    if asistente.modo == .interprete {
      return "Pulsa quién habla, o activa Conversación y hablad por turnos. El otro idioma es \(asistente.idioma.nombre); se cambia en Ajustes."
    }
    return "Pulsa Preguntar y habla. En Ideas tienes las cien cosas que puedes pedir."
  }

  @ViewBuilder private var botones: some View {
    if asistente.modo == .interprete {
      HStack(spacing: 10) {
        boton("Hablo yo", "person") { asistente.preguntar() }
        boton("Habla en \(asistente.idioma.nombre)", "person.wave.2") { asistente.preguntar(otraPersona: true) }
      }
    } else {
      LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
        ForEach(asistente.modo.botones) { rapido in
          boton(rapido.titulo, rapido.icono) { asistente.usar(rapido.pregunta, conFoto: rapido.conFoto) }
        }
        if asistente.modo == .general {
          ForEach(asistente.botonesPropios, id: \.self) { texto in
            boton(texto, "star") { asistente.usar(texto) }
          }
        }
      }
    }
  }

  private func boton(_ titulo: String, _ icono: String, _ accion: @escaping () -> Void) -> some View {
    Button(action: accion) {
      Label(titulo, systemImage: icono).font(.subheadline).lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity).padding(.vertical, 5)
    }
    .buttonStyle(.bordered).tint(.cyan).disabled(!libre)
  }

  private var entrada: some View {
    HStack(spacing: 10) {
      PhotosPicker(selection: $fotoElegida, matching: .images) { Image(systemName: "photo").font(.title3) }
        .accessibilityLabel("Preguntar por una foto de la galería")
      TextField("O escríbelo aquí", text: $escrito).focused($escribiendo).submitLabel(.send).onSubmit(enviar)
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(Color(.secondarySystemBackground), in: Capsule())
      if !escrito.isEmpty {
        Button(action: enviar) { Image(systemName: "arrow.up.circle.fill").font(.title2) }.accessibilityLabel("Enviar")
      }
    }
    .disabled(!libre)
  }

  private func enviar() {
    let texto = escrito.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !texto.isEmpty else { return }
    escrito = ""
    escribiendo = false
    asistente.usar(texto)
  }

  @ViewBuilder private var controles: some View {
    if libre {
      HStack(spacing: 10) {
        lateral("Conversación", "bubble.left.and.bubble.right") { asistente.conversar() }
        Button { asistente.preguntar() } label: {
          Label("Preguntar", systemImage: "mic.fill").font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity).padding(.vertical, 12)
        }
        .buttonStyle(.borderedProminent)
        lateral("Manos libres", "ear") { asistente.manosLibres() }
      }
    } else {
      Button { asistente.parar() } label: {
        Label(textoFase, systemImage: "stop.fill").font(.title3.bold()).frame(maxWidth: .infinity).padding(.vertical, 12)
      }
      .buttonStyle(.borderedProminent).tint(.red)
      .sensoryFeedback(.impact, trigger: asistente.fase)
    }
  }

  private func lateral(_ titulo: String, _ icono: String, _ accion: @escaping () -> Void) -> some View {
    Button(action: accion) {
      VStack(spacing: 3) {
        Image(systemName: icono).font(.title3)
        Text(titulo).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
      }
      .frame(width: 76)
    }
  }

  private var textoFase: String {
    switch asistente.fase {
    case .quieto: return "Preguntar"
    case .esperando: return "Di «\(asistente.claveDeVoz)» · Parar"
    case .escuchando: return "Te escucho…"
    case .mirando: return "Mirando…"
    case .pensando: return "Pensando…"
    case .hablando: return "Parar"
    }
  }
}
