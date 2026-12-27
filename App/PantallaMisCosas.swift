import MapKit
import SwiftUI

/// Todo lo guardado, por cajones y en un mapa.
struct PantallaMisCosas: View {
  @Environment(Asistente.self) private var asistente

  var body: some View {
    NavigationStack {
      List {
        let conSitio = asistente.almacen.registros.filter { $0.latitud != nil }
        if !conSitio.isEmpty {
          NavigationLink { MapaDeRegistros(registros: conSitio) } label: { Label("Mapa", systemImage: "map") }
        }
        ForEach(Coleccion.allCases) { coleccion in
          let cuantos = asistente.almacen.registros.filter { $0.coleccion == coleccion }.count
          if cuantos > 0 {
            NavigationLink { ListaDeRegistros(coleccion: coleccion) } label: {
              LabeledContent { Text("\(cuantos)") } label: { Label(coleccion.nombre, systemImage: coleccion.icono) }
            }
          }
        }
      }
      .overlay {
        if asistente.almacen.registros.isEmpty {
          ContentUnavailableView(
            "Todavía no hay nada", systemImage: "tray",
            description: Text("Prueba con «apunta leche en la compra» o «he aparcado aquí»."))
        }
      }
      .navigationTitle("Mis cosas")
    }
  }
}

struct ListaDeRegistros: View {
  @Environment(Asistente.self) private var asistente
  let coleccion: Coleccion
  @State private var busqueda = ""

  private var registros: [Registro] {
    Busqueda.filtrar(asistente.almacen.registros, coleccion: coleccion, texto: busqueda, limite: 1000)
  }

  var body: some View {
    List {
      ForEach(registros) { registro in
        NavigationLink { DetalleRegistro(id: registro.id) } label: { FilaRegistro(registro: registro) }
          .swipeActions(edge: .leading) {
            Button(registro.hecho ? "Deshacer" : "Hecho") {
              asistente.almacen.modificar(registro.id) { $0.hecho.toggle() }
            }.tint(.green)
          }
      }
      .onDelete { indices in
        let fuera = Set(indices.map { registros[$0].id })
        asistente.almacen.borrar { fuera.contains($0.id) }
      }
    }
    .searchable(text: $busqueda, prompt: "Buscar")
    .navigationTitle(coleccion.nombre)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      Button { compartir() } label: { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("Compartir")
    }
  }

  private func compartir() {
    if coleccion == .tarjetas {
      let archivo = URL.temporaryDirectory.appending(path: "tarjetas-anki.txt")
      try? Repaso.paraAnki(asistente.almacen.registros).write(to: archivo, atomically: true, encoding: .utf8)
      asistente.compartir = .init(cosas: [archivo])
    } else {
      let lineas = registros.map { registro in
        [registro.hecho ? "[x] \(registro.titulo)" : registro.titulo, registro.detalle, registro.importe.map { "\($0) €" }]
          .compactMap { $0 }.joined(separator: " · ")
      }
      asistente.compartir = .init(cosas: [lineas.joined(separator: "\n")])
    }
  }
}

struct FilaRegistro: View {
  let registro: Registro

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(registro.titulo).strikethrough(registro.hecho).foregroundStyle(registro.hecho ? .secondary : .primary).lineLimit(2)
      let extras = [
        registro.cantidad.map { "\($0.formatted()) \(registro.unidad ?? "")" }, registro.importe.map { "\($0.formatted()) €" },
        registro.asignatura, registro.vence.map { "vence \($0.formatted(date: .abbreviated, time: .omitted))" },
        registro.fecha.formatted(date: .abbreviated, time: .shortened),
      ].compactMap { $0 }
      Text(extras.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
    }
  }
}

struct DetalleRegistro: View {
  @Environment(Asistente.self) private var asistente
  let id: String

  var body: some View {
    if let registro = asistente.almacen.registros.first(where: { $0.id == id }) {
      List {
        if let foto = asistente.almacen.foto(registro) {
          Image(uiImage: foto).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12))
        }
        Section {
          FilaRegistro(registro: registro)
          if let detalle = registro.detalle { Text(detalle).textSelection(.enabled) }
        }
        if let latitud = registro.latitud, let longitud = registro.longitud {
          let sitio = CLLocationCoordinate2D(latitude: latitud, longitude: longitud)
          Map(initialPosition: .region(MKCoordinateRegion(center: sitio, latitudinalMeters: 400, longitudinalMeters: 400))) {
            Marker(registro.titulo, coordinate: sitio)
          }
          .frame(height: 220).listRowInsets(EdgeInsets())
          Button("Llévame") {
            if let url = Rutas.url(destino: "\(latitud),\(longitud)", modo: .andando, google: false) {
              Task { await asistente.abrir(url) }
            }
          }
        }
      }
      .navigationTitle(registro.coleccion.nombre).navigationBarTitleDisplayMode(.inline)
    } else {
      ContentUnavailableView("Ya no existe", systemImage: "trash")
    }
  }
}

struct MapaDeRegistros: View {
  let registros: [Registro]

  var body: some View {
    Map {
      ForEach(registros) { registro in
        Marker(
          registro.titulo, systemImage: registro.coleccion.icono,
          coordinate: CLLocationCoordinate2D(latitude: registro.latitud ?? 0, longitude: registro.longitud ?? 0))
      }
    }
    .navigationTitle("Mapa").navigationBarTitleDisplayMode(.inline)
  }
}
