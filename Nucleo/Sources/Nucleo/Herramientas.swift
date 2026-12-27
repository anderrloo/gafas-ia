import Foundation

/// Las herramientas que la IA puede usar. Aquí solo se describen; quien las ejecuta es `Herramientero`.
enum Herramienta: String, CaseIterable {
  case mirar, foto_anterior, ver_foto_guardada, guardar, buscar, modificar, borrar, sumar, calcular, recordatorio,
    crear_evento, ver_agenda, temporizador, cancelar_temporizadores, tiempo, abrir_ruta, sitios_cerca, que_hay_aqui,
    wikipedia, cambiar_moneda, producto_por_codigo, medicamento, proximo_autobus, preparar_mensaje, compartir_texto,
    crear_pdf, buscar_objeto, siguiente_tarjeta, calificar_tarjeta, estadisticas_estudio, cambiar_modo, ajustar_voz

  private struct Dato {
    let nombre: String
    let tipo: String
    let explicacion: String
    var opciones: [String]?
    var obligatorio = false
  }

  private static func t(_ nombre: String, _ explicacion: String, _ opciones: [String]? = nil, si: Bool = false) -> Dato {
    Dato(nombre: nombre, tipo: "string", explicacion: explicacion, opciones: opciones, obligatorio: si)
  }
  private static func n(_ nombre: String, _ explicacion: String, si: Bool = false) -> Dato {
    Dato(nombre: nombre, tipo: "number", explicacion: explicacion, obligatorio: si)
  }
  private static func b(_ nombre: String, _ explicacion: String) -> Dato {
    Dato(nombre: nombre, tipo: "boolean", explicacion: explicacion)
  }

  private var ficha: (String, [Dato]) {
    let colecciones = Coleccion.allCases.map(\.rawValue)
    typealias H = Herramienta
    switch self {
    case .mirar: return ("Saca una foto con las gafas de lo que mira la persona ahora.", [])
    case .foto_anterior: return ("Trae la foto anterior a la última, para comparar qué ha cambiado.", [])
    case .ver_foto_guardada: return ("Trae la foto de un registro guardado.", [H.t("id", "id del registro", si: true)])
    case .guardar:
      return (
        "Guarda algo en la memoria. Usa la colección que corresponda; notas si ninguna encaja.",
        [
          H.t("coleccion", "Dónde se guarda", colecciones.filter { $0 != "conversaciones" }, si: true),
          H.t("titulo", "Nombre corto. En tarjetas, la pregunta", si: true),
          H.t("detalle", "Texto completo. En tarjetas, la respuesta"),
          H.n("cantidad", "Unidades, kilos levantados o porcentaje de aciertos"), H.t("unidad", "kg, uds, l, %"),
          H.n("importe", "Euros por unidad"), H.t("asignatura", "Solo para estudio"),
          H.t("vence", "Fecha de caducidad, garantía o examen"), H.b("con_foto", "Adjuntar la última foto"),
          H.b("con_ubicacion", "Guardar dónde está ahora"),
        ]
      )
    case .buscar:
      return (
        "Busca en la memoria. Sin texto devuelve lo más reciente de la colección.",
        [
          H.t("coleccion", "Limitar a una colección", colecciones), H.t("texto", "Palabras que buscar"),
          H.t("desde", "Fecha inicial"), H.t("hasta", "Fecha final"),
        ]
      )
    case .modificar:
      return (
        "Cambia un registro, por ejemplo tachar algo de la compra con hecho.",
        [
          H.t("id", "id del registro", si: true), H.b("hecho", "Marcar como hecho o comprado"), H.t("titulo", "Título nuevo"),
          H.t("detalle", "Detalle nuevo"), H.n("cantidad", "Cantidad nueva"), H.n("importe", "Importe nuevo"),
          H.t("vence", "Fecha nueva"),
        ]
      )
    case .borrar:
      return ("Borra registros por id, o vacía una colección si la persona lo ha confirmado.",
        [H.t("ids", "ids separados por comas"), H.t("vaciar", "Colección que vaciar", colecciones)])
    case .sumar:
      return (
        "Suma importes o cantidades de una colección: gastos del mes, total del carrito, kilos.",
        [
          H.t("coleccion", "Colección", colecciones, si: true), H.t("campo", "Qué sumar", ["importe", "cantidad"], si: true),
          H.t("texto", "Solo lo que contenga esto"), H.t("desde", "Fecha inicial"), H.t("hasta", "Fecha final"),
          H.t("agrupar", "Desglosar", ["titulo", "mes", "asignatura"]),
        ]
      )
    case .calcular: return ("Calcula con exactitud.", [H.t("expresion", "Por ejemplo (12.5+8)/3", si: true)])
    case .recordatorio:
      return (
        "Crea un recordatorio en el iPhone, por fecha o al llegar a un sitio o salir de él.",
        [
          H.t("titulo", "Qué recordar", si: true), H.t("fecha", "Cuándo avisar"),
          H.t("lugar", "Nombre o dirección del sitio, o 'aqui'"), H.t("al", "Cuándo, si hay lugar", ["llegar", "salir"]),
          H.t("repetir", "Repetición", ["diario", "semanal", "mensual"]),
        ]
      )
    case .crear_evento:
      return (
        "Crea un evento en el calendario del iPhone.",
        [
          H.t("titulo", "Título", si: true), H.t("inicio", "Fecha y hora", si: true), H.t("fin", "Fecha y hora de fin"),
          H.t("lugar", "Lugar"), H.t("notas", "Notas"),
        ]
      )
    case .ver_agenda:
      return ("Lee eventos y recordatorios pendientes entre dos fechas.",
        [H.t("desde", "Fecha inicial", si: true), H.t("hasta", "Fecha final", si: true)])
    case .temporizador:
      return ("Pone un temporizador con aviso sonoro.",
        [H.n("segundos", "Duración", si: true), H.t("nombre", "Para qué es")])
    case .cancelar_temporizadores: return ("Quita los temporizadores en marcha.", [])
    case .tiempo:
      return ("Previsión del tiempo.", [H.t("lugar", "Ciudad; vacío para donde está"), H.n("dias", "De 1 a 7")])
    case .abrir_ruta:
      return (
        "Abre el mapa con indicaciones por voz. Para volver al coche usa sus coordenadas guardadas.",
        [
          H.t("destino", "Nombre, dirección o coordenadas", si: true),
          H.t("modo", "Cómo va", ["andando", "coche", "transporte", "bici"]),
        ]
      )
    case .sitios_cerca:
      return ("Busca negocios y sitios alrededor.", [H.t("busqueda", "Farmacia, cajero, gimnasio…", si: true)])
    case .que_hay_aqui: return ("Artículos de Wikipedia sobre lugares a menos de 500 metros.", [])
    case .wikipedia: return ("Busca en Wikipedia en español.", [H.t("consulta", "Qué buscar", si: true)])
    case .cambiar_moneda:
      return ("Cambia un importe de moneda con el tipo del Banco Central Europeo.",
        [H.n("importe", "Cantidad", si: true), H.t("de", "Código, como USD", si: true), H.t("a", "Código; por defecto EUR")])
    case .producto_por_codigo:
      return ("Ingredientes y nutrición de un producto por su código de barras.", [H.t("codigo", "Cifras del código", si: true)])
    case .medicamento:
      return (
        "Lee en voz alta la ficha técnica oficial (CIMA, AEMPS). El texto se lee tal cual a la persona.",
        [
          H.t("nombre", "Nombre del medicamento"), H.t("codigo", "Código nacional o de barras, si se ve"),
          H.t("apartado", "Qué leer", ["resumen"] + Servicios.apartados.keys.sorted()),
          H.t("sobre", "Leer solo lo que mencione esto, por ejemplo alcohol o warfarina"),
        ]
      )
    case .proximo_autobus:
      return ("Próximos autobuses de Tuvisa en Vitoria-Gasteiz.",
        [H.t("parada", "Nombre de la parada; vacío para las más cercanas"), H.t("linea", "Línea")])
    case .preparar_mensaje:
      return (
        "Abre WhatsApp, Mensajes o Mail con el texto escrito. La persona elige destinatario y envía.",
        [
          H.t("canal", "Dónde", ["whatsapp", "sms", "correo"], si: true), H.t("texto", "Mensaje", si: true),
          H.t("asunto", "Solo para correo"),
        ]
      )
    case .compartir_texto:
      return ("Abre el menú de compartir con un texto largo ya redactado: anuncio, resumen, tabla.",
        [H.t("texto", "Texto completo", si: true)])
    case .crear_pdf:
      return ("Convierte las últimas fotos en un PDF escaneado.",
        [H.t("nombre", "Nombre del archivo", si: true), H.n("paginas", "Cuántas fotos; por defecto 1")])
    case .buscar_objeto:
      return ("Mira varias veces seguidas y guía a la persona hasta encontrar algo en una estantería o habitación.",
        [H.t("objeto", "Qué buscar", si: true)])
    case .siguiente_tarjeta:
      return ("Da la siguiente tarjeta de estudio que toca repasar.", [H.t("asignatura", "Solo esta asignatura")])
    case .calificar_tarjeta:
      return ("Apunta cómo ha ido una tarjeta y decide cuándo vuelve a salir.",
        [H.t("id", "id de la tarjeta", si: true), H.n("nota", "De 0, ni idea, a 5, perfecta", si: true)])
    case .estadisticas_estudio: return ("Aciertos por asignatura y tarjetas pendientes.", [])
    case .cambiar_modo: return ("Cambia de modo.", [H.t("modo", "Modo", Modo.allCases.map(\.rawValue), si: true)])
    case .ajustar_voz:
      return ("Cambia la velocidad de la voz.", [H.t("velocidad", "Cómo", ["mas_lenta", "normal", "mas_rapida"], si: true)])
    }
  }

  var declaracion: [String: Any] {
    let (explicacion, datos) = ficha
    var salida: [String: Any] = ["name": rawValue, "description": explicacion]
    guard !datos.isEmpty else { return salida }
    var propiedades: [String: Any] = [:]
    for dato in datos {
      var propiedad: [String: Any] = ["type": dato.tipo, "description": dato.explicacion]
      if let opciones = dato.opciones { propiedad["enum"] = opciones }
      propiedades[dato.nombre] = propiedad
    }
    var parametros: [String: Any] = ["type": "object", "properties": propiedades]
    let obligatorios = datos.filter(\.obligatorio).map(\.nombre)
    if !obligatorios.isEmpty { parametros["required"] = obligatorios }
    salida["parameters"] = parametros
    return salida
  }

  /// El intérprete solo traduce: no necesita herramientas y así responde antes.
  static func para(_ modo: Modo) -> [[String: Any]] {
    modo == .interprete ? [] : allCases.map(\.declaracion)
  }
}
