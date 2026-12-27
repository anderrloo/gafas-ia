import MWDATCamera
import MWDATCore
import Observation
import UIKit

/// Habla con las gafas a través del SDK oficial de Meta y saca una foto cuando se le pide.
@Observable
@MainActor
final class CamaraGafas {
  private(set) var registro: RegistrationState = .unavailable
  private(set) var hayGafas = false
  var aviso: String?

  /// Si el SDK de Meta no arranca, aquí queda el motivo y `meta` se queda vacío:
  /// la app abre igual y se puede probar con fotos de la galería.
  private(set) var falloDelSDK: String?

  @ObservationIgnored private var meta: (any WearablesInterface)?
  @ObservationIgnored private var selector: AutoDeviceSelector?
  @ObservationIgnored private var sesion: DeviceSession?
  @ObservationIgnored private var ultimoVideo: MWDATCamera.Stream?

  init() {
    do {
      // Hay que configurar el SDK antes de usar Wearables.shared; si no, la app se cierra.
      try Wearables.configure()
    } catch {
      falloDelSDK = "El SDK de Meta no ha arrancado: \(error)"
      NSLog("%@", falloDelSDK ?? "")
      return
    }
    let meta = Wearables.shared
    let selector = AutoDeviceSelector(wearables: meta)
    self.meta = meta
    self.selector = selector
    registro = meta.registrationState
    Task { [weak self] in
      for await estado in meta.registrationStateStream() { self?.registro = estado }
    }
    Task { [weak self] in
      for await gafas in selector.activeDeviceStream() { self?.hayGafas = gafas != nil }
    }
  }

  // MARK: Vincular con la app Meta AI

  func vincular() {
    intentar { try await $0.startRegistration() }
  }

  func desvincular() {
    cerrarSesion()
    intentar { try await $0.startUnregistration() }
  }

  func actualizarGafas() {
    intentar { try await $0.openDATGlassesAppUpdate() }
  }

  /// Meta AI vuelve a esta app con un enlace después de vincular o de dar permiso.
  func recibir(url: URL) {
    let datos = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
    guard datos?.contains(where: { $0.name == "metaWearablesAction" }) == true else { return }
    intentar { _ = try await $0.handleUrl(url) }
  }

  private func intentar(_ accion: @escaping @MainActor (any WearablesInterface) async throws -> Void) {
    aviso = nil
    guard let meta else {
      aviso = falloDelSDK
      return
    }
    Task {
      do { try await accion(meta) } catch { aviso = error.localizedDescription }
    }
  }

  // MARK: Fotos

  func sacarFoto() async throws -> UIImage {
    guard let meta, let selector else {
      throw ErrorIA(mensaje: falloDelSDK ?? "El SDK de Meta no está disponible.")
    }
    guard registro == .registered else {
      throw ErrorIA(mensaje: "Primero vincula las gafas en Ajustes.")
    }
    let sesion = try await sesionAbierta(meta, selector)
    if try await meta.checkPermissionStatus(.camera) != .granted {
      // Salta un momento a la app Meta AI para pedir el permiso y vuelve.
      guard try await meta.requestPermission(.camera) == .granted else {
        throw ErrorIA(mensaje: "Da permiso de cámara en la app Meta AI para que pueda ver.")
      }
    }
    return try await capturar(en: sesion)
  }

  func cerrarSesion() {
    sesion?.stop()
    sesion = nil
  }

  /// Conectar tarda unos segundos, así que se reutiliza la sesión si sigue abierta.
  private func sesionAbierta(
    _ meta: any WearablesInterface, _ selector: AutoDeviceSelector
  ) async throws -> DeviceSession {
    if let actual = sesion {
      if actual.state == .started { return actual }
      cerrarSesion()
      _ = try await esperar(segundos: 5) { actual.state == .stopped }
    }

    do {
      let nueva = try meta.createSession(deviceSelector: selector)
      sesion = nueva
      let fallo = Caja<DeviceSessionError>()
      let avisos = ListenerTokenBag()
      nueva.errorPublisher.listen { error in fallo.valor = error }.store(in: avisos)
      defer { avisos.clear() }

      try nueva.start()
      let abierta = try await esperar(segundos: 20) {
        if let error = fallo.valor { throw error }
        return nueva.state == .started
      }
      guard abierta else {
        throw ErrorIA(mensaje: "Las gafas no responden. Póntelas y prueba otra vez.")
      }
      return nueva
    } catch {
      cerrarSesion()
      throw Self.explicar(error)
    }
  }

  private func capturar(en sesion: DeviceSession) async throws -> UIImage {
    // La cámara anterior tiene que terminar de cerrarse antes de abrir otra.
    if let anterior = ultimoVideo {
      _ = try await esperar(segundos: 5) { anterior.state == .stopped }
    }

    // 504x896 a 15 imágenes por segundo es lo que cabe por Bluetooth.
    let ajustes = StreamConfiguration(videoCodec: .raw, resolution: .medium, frameRate: 15)
    guard let camara = try sesion.addCamera(config: ajustes) else {
      throw ErrorIA(mensaje: "La cámara no ha arrancado. Prueba otra vez.")
    }
    let video = camara.stream
    ultimoVideo = video

    let imagen = Caja<UIImage>()
    let foto = Caja<Data>()
    let fallo = Caja<StreamError>()
    let fotoFallida = Caja<Bool>()
    let avisos = ListenerTokenBag()
    video.videoFramePublisher.listen { fotograma in
      if let nueva = fotograma.makeUIImage() { imagen.valor = nueva }
    }.store(in: avisos)
    video.photoDataPublisher.listen { nueva in foto.valor = nueva.data }.store(in: avisos)
    video.errorPublisher.listen { error in
      if error == .photoCaptureFailed { fotoFallida.valor = true } else { fallo.valor = error }
    }.store(in: avisos)
    defer {
      camara.stop()
      avisos.clear()
    }
    video.start()

    let hayImagen = try await esperar(segundos: 20) {
      if let error = fallo.valor { throw error }
      return video.state == .streaming && imagen.valor != nil
    }
    guard hayImagen else {
      throw ErrorIA(mensaje: "No llega imagen de las gafas. Comprueba que las llevas puestas y abiertas.")
    }

    // La foto fija se lee mejor que el vídeo. Si no llega, vale el último fotograma.
    if video.capturePhoto(format: .jpeg) {
      _ = try await esperar(segundos: 8) {
        foto.valor != nil || fotoFallida.valor == true || fallo.valor != nil
      }
    }
    if let datos = foto.valor, let nitida = UIImage(data: datos) { return nitida }
    if let ultima = imagen.valor { return ultima }
    throw ErrorIA(mensaje: "La foto no ha llegado. Prueba otra vez.")
  }

  private static func explicar(_ error: any Error) -> any Error {
    guard let deSesion = error as? DeviceSessionError else { return error }
    switch deSesion {
    case .deviceNotWorn:
      return ErrorIA(mensaje: "Ponte las gafas y pregunta otra vez.")
    case .noEligibleDevice:
      return ErrorIA(mensaje: "No encuentro las gafas. Póntelas y mira que el modo desarrollador siga activado en Meta AI.")
    case .datAppOnTheGlassesUpdateRequired:
      return ErrorIA(mensaje: "Las gafas necesitan una actualización. Pulsa Actualizar gafas en Ajustes.")
    default:
      return error
    }
  }
}
