import MWDATCore
import SwiftUI

struct PantallaAjustes: View {
  @Environment(Asistente.self) private var asistente
  @Environment(\.dismiss) private var cerrar
  @State private var clave = ""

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
          Picker("Modelo", selection: $asistente.modelo) {
            ForEach(ModeloGemini.allCases) { Text($0.nombre).tag($0) }
          }
        } header: {
          Text("Gemini")
        } footer: {
          Text("La clave se guarda cifrada en este iPhone. La pregunta y la foto se envían a Google para responder.")
        }

        Section("Sobre ti") {
          TextField(
            "Ej.: no como cebolla, busco mucha proteína y buen precio por kilo", text: $asistente.perfil, axis: .vertical
          )
          .lineLimit(3...8)
        }

        Section("Rutas y voz") {
          Toggle("Usar Google Maps", isOn: $asistente.usarGoogleMaps)
          VStack(alignment: .leading) {
            Text("Velocidad de la voz")
            Slider(value: $asistente.velocidad, in: 0.4...0.65)
          }
        }
      }
      .navigationTitle("Ajustes")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { Button("Hecho") { cerrar() } }
    }
  }
}
