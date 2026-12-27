import CoreImage
import UIKit
import Vision

/// Trabajos con la foto que hace el propio iPhone, sin internet: leer códigos y enderezar documentos.
enum Escaner {
  static func codigos(en imagen: UIImage) async -> [String] {
    await Task.detached {
      guard let foto = imagen.cgImage else { return [] }
      let peticion = VNDetectBarcodesRequest()
      #if targetEnvironment(simulator)
        // El simulador no tiene el chip que usan las versiones nuevas del lector.
        peticion.revision = VNDetectBarcodesRequestRevision1
      #endif
      try? VNImageRequestHandler(cgImage: foto, orientation: imagen.orientacion).perform([peticion])
      let textos = (peticion.results ?? []).compactMap(\.payloadStringValue)
      return Array(Set(textos)).sorted()
    }.value
  }

  static func pdf(_ fotos: [UIImage], nombre: String) async throws -> URL {
    try await Task.detached {
      let paginas = fotos.map { enderezar($0) }
      let permitidos = nombre.filter { $0.isLetter || $0.isNumber || " -_".contains($0) }
      let destino = URL.documentsDirectory.appending(path: "\(permitidos.isEmpty ? "documento" : permitidos).pdf")
      try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).writePDF(to: destino) { hoja in
        for pagina in paginas {
          let escala = min(595 / pagina.size.width, 842 / pagina.size.height)
          let medida = CGSize(width: pagina.size.width * escala, height: pagina.size.height * escala)
          hoja.beginPage()
          pagina.draw(in: CGRect(x: (595 - medida.width) / 2, y: (842 - medida.height) / 2, width: medida.width, height: medida.height))
        }
      }
      return destino
    }.value
  }

  /// Recorta el papel y corrige la perspectiva. Si no encuentra un papel, deja la foto como está.
  private static func enderezar(_ imagen: UIImage) -> UIImage {
    guard let foto = imagen.cgImage else { return imagen }
    let peticion = VNDetectDocumentSegmentationRequest()
    try? VNImageRequestHandler(cgImage: foto, orientation: imagen.orientacion).perform([peticion])
    guard let papel = peticion.results?.first, papel.confidence > 0.6 else { return imagen }
    let base = CIImage(cgImage: foto).oriented(imagen.orientacion)
    let medida = base.extent
    func punto(_ p: CGPoint) -> CIVector { CIVector(x: p.x * medida.width, y: p.y * medida.height) }
    let recta = base.applyingFilter(
      "CIPerspectiveCorrection",
      parameters: [
        "inputTopLeft": punto(papel.topLeft), "inputTopRight": punto(papel.topRight),
        "inputBottomLeft": punto(papel.bottomLeft), "inputBottomRight": punto(papel.bottomRight),
      ])
    guard let final = CIContext().createCGImage(recta, from: recta.extent) else { return imagen }
    return UIImage(cgImage: final)
  }
}

extension UIImage {
  var orientacion: CGImagePropertyOrientation {
    switch imageOrientation {
    case .up: return .up
    case .down: return .down
    case .left: return .left
    case .right: return .right
    case .upMirrored: return .upMirrored
    case .downMirrored: return .downMirrored
    case .leftMirrored: return .leftMirrored
    case .rightMirrored: return .rightMirrored
    @unknown default: return .up
    }
  }

  /// Reduce la foto antes de enviarla: se sube antes y los textos se siguen leyendo.
  func jpegParaEnviar(ladoMaximo: CGFloat = 1600) -> Data? {
    let lado = max(size.width, size.height)
    guard lado > 0 else { return nil }
    let escala = min(1, ladoMaximo / lado)
    let nuevo = CGSize(width: size.width * escala, height: size.height * escala)
    let formato = UIGraphicsImageRendererFormat()
    formato.scale = 1
    return UIGraphicsImageRenderer(size: nuevo, format: formato).jpegData(withCompressionQuality: 0.85) { _ in
      draw(in: CGRect(origin: .zero, size: nuevo))
    }
  }
}
