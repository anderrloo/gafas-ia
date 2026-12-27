import CoreLocation
import EventKit
import UserNotifications

/// Calendario, recordatorios y temporizadores del iPhone.
@MainActor
final class Agenda {
  private let tienda = EKEventStore()
  private let presentador = PresentadorDeAvisos()

  init() { UNUserNotificationCenter.current().delegate = presentador }

  func crearEvento(titulo: String, inicio: Date, fin: Date?, lugar: String?, notas: String?) async throws {
    guard try await tienda.requestFullAccessToEvents() else { throw Self.sinPermiso("Calendarios") }
    let evento = EKEvent(eventStore: tienda)
    evento.title = titulo
    evento.startDate = inicio
    evento.endDate = fin.flatMap { $0 > inicio ? $0 : nil } ?? inicio.addingTimeInterval(3600)
    evento.location = lugar
    evento.notes = notas
    evento.calendar = tienda.defaultCalendarForNewEvents
    evento.addAlarm(EKAlarm(relativeOffset: -1800))
    try tienda.save(evento, span: .thisEvent, commit: true)
  }

  func crearRecordatorio(
    titulo: String, fecha: Date?, lugar: (nombre: String, posicion: CLLocation)?, alSalir: Bool, repetir: String?
  ) async throws {
    guard try await tienda.requestFullAccessToReminders() else { throw Self.sinPermiso("Recordatorios") }
    let recordatorio = EKReminder(eventStore: tienda)
    recordatorio.title = titulo
    recordatorio.calendar = tienda.defaultCalendarForNewReminders()
    if let fecha {
      recordatorio.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fecha)
      recordatorio.addAlarm(EKAlarm(absoluteDate: fecha))
      let frecuencias: [String: EKRecurrenceFrequency] = ["diario": .daily, "semanal": .weekly, "mensual": .monthly]
      if let frecuencia = repetir.flatMap({ frecuencias[$0] }) {
        recordatorio.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: frecuencia, interval: 1, end: nil))
      }
    }
    if let lugar {
      // La vigilancia del sitio la hace la app Recordatorios de Apple, así no gasta batería la nuestra.
      let sitio = EKStructuredLocation(title: lugar.nombre)
      sitio.geoLocation = lugar.posicion
      sitio.radius = 150
      let alarma = EKAlarm()
      alarma.structuredLocation = sitio
      alarma.proximity = alSalir ? .leave : .enter
      recordatorio.addAlarm(alarma)
    }
    try tienda.save(recordatorio, commit: true)
  }

  func ver(desde: Date, hasta: Date) async throws -> [String: Any] {
    var salida: [String: Any] = [:]
    if try await tienda.requestFullAccessToEvents() {
      let filtro = tienda.predicateForEvents(withStart: desde, end: hasta, calendars: nil)
      salida["eventos"] = tienda.events(matching: filtro).prefix(30).map { evento -> [String: Any] in
        var datos: [String: Any] = [
          "titulo": evento.title ?? "", "inicio": Fechas.texto(evento.startDate), "fin": Fechas.texto(evento.endDate),
        ]
        if evento.isAllDay { datos["todo_el_dia"] = true }
        if let lugar = evento.location, !lugar.isEmpty { datos["lugar"] = lugar }
        return datos
      }
    } else {
      salida["eventos"] = "sin permiso de calendario"
    }
    if try await tienda.requestFullAccessToReminders() {
      let filtro = tienda.predicateForIncompleteReminders(withDueDateStarting: nil, ending: hasta, calendars: nil)
      salida["recordatorios"] = await Self.recordatorios(tienda, filtro)
    } else {
      salida["recordatorios"] = "sin permiso de recordatorios"
    }
    return salida
  }

  func temporizador(segundos: Double, nombre: String) async throws {
    let centro = UNUserNotificationCenter.current()
    guard try await centro.requestAuthorization(options: [.alert, .sound]) else { throw Self.sinPermiso("Notificaciones") }
    let aviso = UNMutableNotificationContent()
    aviso.title = "Tiempo"
    aviso.body = nombre
    aviso.sound = .default
    aviso.interruptionLevel = .active
    let disparo = UNTimeIntervalNotificationTrigger(timeInterval: max(1, segundos), repeats: false)
    try await centro.add(UNNotificationRequest(identifier: UUID().uuidString, content: aviso, trigger: disparo))
  }

  func cancelarTemporizadores() { UNUserNotificationCenter.current().removeAllPendingNotificationRequests() }

  private static func sinPermiso(_ que: String) -> ErrorIA {
    ErrorIA(mensaje: "Falta el permiso de \(que). Actívalo en los Ajustes del iPhone, en Gafas IA.")
  }

  nonisolated private static func recordatorios(_ tienda: EKEventStore, _ filtro: NSPredicate) async -> [[String: String]] {
    await withCheckedContinuation { continuar in
      tienda.fetchReminders(matching: filtro) { lista in
        let datos = (lista ?? []).prefix(30).map { recordatorio -> [String: String] in
          var datos = ["titulo": recordatorio.title ?? ""]
          if let fecha = recordatorio.dueDateComponents.flatMap({ Calendar.current.date(from: $0) }) {
            datos["fecha"] = Fechas.texto(fecha)
          }
          return datos
        }
        continuar.resume(returning: Array(datos))
      }
    }
  }
}

/// Hace que los avisos suenen también con la app abierta.
final class PresentadorDeAvisos: NSObject, UNUserNotificationCenterDelegate {
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions { [.banner, .sound] }
}
