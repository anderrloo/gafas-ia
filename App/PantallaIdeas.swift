import SwiftUI

/// Las cien cosas que se pueden pedir, con un ejemplo de cada una.
struct PantallaIdeas: View {
  @Environment(Asistente.self) private var asistente
  @Binding var pestana: Int
  @State private var busqueda = ""

  var body: some View {
    NavigationStack {
      List {
        ForEach(Idea.grupos, id: \.self) { grupo in
          let ideas = Idea.todas.filter { $0.grupo == grupo && coincide($0) }
          if !ideas.isEmpty {
            Section(grupo) { ForEach(ideas) { fila($0) } }
          }
        }
      }
      .navigationTitle("Qué puedo pedirle")
      .searchable(text: $busqueda, prompt: "Buscar")
    }
  }

  private func coincide(_ idea: Idea) -> Bool {
    let buscado = Intencion.normalizar(busqueda)
    return buscado.isEmpty || Intencion.normalizar(idea.titulo + " " + idea.ejemplo).contains(buscado)
  }

  @ViewBuilder private func fila(_ idea: Idea) -> some View {
    let texto = VStack(alignment: .leading, spacing: 3) {
      Text(idea.titulo).foregroundStyle(.primary)
      Text(idea.ejemplo).font(.subheadline).foregroundStyle(.secondary)
    }
    if let conFoto = idea.conFoto {
      Button {
        if let modo = idea.modo { asistente.modo = modo }
        pestana = 0
        asistente.usar(idea.ejemplo, conFoto: conFoto)
      } label: {
        HStack {
          texto
          Spacer()
          Image(systemName: conFoto ? "camera" : "play").foregroundStyle(.cyan)
        }
      }
      .disabled(asistente.fase != .quieto)
    } else {
      texto
    }
  }
}
