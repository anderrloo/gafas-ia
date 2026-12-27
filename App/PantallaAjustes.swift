import MWDATCore
import SwiftUI

struct PantallaAjustes: View {
  @Environment(Asistente.self) private var asistente
  @State private var clave = ""
  @State private var botonNuevo = ""

  var body: some View {
    @Bindable var asistente = asistente
    NavigationStack {
      Form {
        Section {
          if asistente.gafas.registro == .registered {
            LabeledContent("Estado", value: asistente.gafas.hayGafas ? "Conectadas" : "Vinculadas")
            Button("Actualizar gafas") { asistente.gafas.actualizarGafas() }
            Button("Desvincular", role: .destructive) { asistente.gafas.desvincular() }
          } else {
            Button("Vincular gafas") { asistente.gafas.vincular() }
          }
          if let aviso = asistente.gafas.aviso { Text(aviso).foregroundStyle(.orange) }
        } header: {
          Text("Gafas")
        } footer: {
          Text("Se abre la app Meta AI para que aceptes. El modo desarrollador tiene que estar activado.")
        }

        Section {
          SecureField(asistente.tieneClave ? "Clave guardada" : "Pega aquí la clave", text: $clave)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
          Button("Guardar clave") {
            asistente.guardarClave(clave)
            clave = ""
          }
          .disabled(clave.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          if asistente.tieneClave {
            Button("Borrar clave", role: .destructive) { asistente.guardarClave("") }
          }
          Picker("Modelo", selection: $asistente.modelo) { ForEach(ModeloGemini.allCases) { Text($0.nombre).tag($0) } }
          LabeledContent("Peticiones de hoy", value: "\(asistente.usoDeHoy)")
        } header: {
          Text("Gemini")
        } footer: {
          Text("La clave se guarda cifrada en este iPhone. Las preguntas, las fotos y los datos que haga falta consultar se envían a Google para responder.")
        }

        Section("Sobre ti") {
          TextField("Ej.: no como cebolla ni lechuga, busco mucha proteína y buen precio por kilo", text: $asistente.perfil, axis: .vertical)
            .lineLimit(3...8)
        }

        Section {
          TextField("Palabra de activación", text: $asistente.claveDeVoz).autocorrectionDisabled()
        } header: {
          Text("Manos libres")
        } footer: {
          Text("Mejor dos palabras, para que no salte sola. Mientras está activo el micrófono sigue abierto y gasta batería del móvil y de las gafas.")
        }

        Section("Voz") {
          Picker("Personalidad", selection: $asistente.personalidad) {
            ForEach(Personalidad.allCases) { Text($0.nombre).tag($0) }
          }
          Picker("Voz", selection: $asistente.vozElegida) {
            Text("Automática").tag("")
            ForEach(Voz.disponibles("es"), id: \.identifier) { Text("\($0.name) (\($0.language))").tag($0.identifier) }
          }
          VStack(alignment: .leading) {
            Text("Velocidad")
            Slider(value: $asistente.velocidad, in: 0.35...0.65)
          }
          Button("Probar la voz") { Task { await asistente.voz.decir("Así sueno con estos ajustes.", velocidad: asistente.velocidad, vozElegida: asistente.vozElegida, mantener: false) } }
            .disabled(asistente.fase != .quieto)
        }

        Section("Idiomas y rutas") {
          Picker("Intérprete e idiomas", selection: $asistente.idioma) {
            ForEach(Idioma.allCases) { Text($0.nombre.capitalized).tag($0) }
          }
          Toggle("Usar Google Maps", isOn: $asistente.usarGoogleMaps)
        }

        Section {
          ForEach(asistente.botonesPropios, id: \.self) { Text($0) }
            .onDelete { asistente.botonesPropios.remove(atOffsets: $0) }
          HStack {
            TextField("Escribe la pregunta del botón", text: $botonNuevo)
            Button("Añadir") {
              let texto = botonNuevo.trimmingCharacters(in: .whitespacesAndNewlines)
              if !asistente.botonesPropios.contains(texto) { asistente.botonesPropios.append(texto) }
              botonNuevo = ""
            }
            .disabled(botonNuevo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
        } header: {
          Text("Botones propios")
        } footer: {
          Text("Salen en el modo Normal. Desliza para borrar.")
        }

        Section {
          Button("Guardar una copia de mis datos") { asistente.compartir = .init(cosas: [asistente.almacen.copia()]) }
            .disabled(asistente.almacen.registros.isEmpty)
        } footer: {
          Text("Lo que guardas está solo en este iPhone. Si borras la app, se pierde.")
        }
      }
      .navigationTitle("Ajustes")
    }
  }
}
