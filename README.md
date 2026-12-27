# Gafas IA

App de iPhone para gafas Ray-Ban Meta: preguntas en voz alta, las gafas sacan una foto y Gemini te contesta al oído.

## Qué hace la versión 1

- Preguntar por lo que ves
- Recomendar qué comprar de una estantería
- Leer, resumir y traducir carteles, cartas y etiquetas
- Abrir rutas en Google Maps o Mapas de Apple

Se lanza con el botón Preguntar, con «Oye Siri, pregunta a Gafas IA» o con el botón de acción del iPhone.

## Instalar

1. En la pestaña **Actions**, abre la última compilación en verde y descarga **GafasIA**. Descomprime el zip.
2. En Windows, abre Sideloadly con el iPhone conectado por cable, arrastra `GafasIA.ipa` y pulsa Start.
3. En el iPhone: Ajustes > Privacidad y seguridad > Modo de desarrollador, y reinicia.
4. En el iPhone: Ajustes > General > VPN y gestión de dispositivos, y confía en tu Apple ID.
5. En la app: Ajustes, vincula las gafas y pega la clave de Gemini.

Con un Apple ID gratuito la app caduca a los 7 días y hay que volver a firmarla.

## Archivos

- `App/Asistente.swift`: el orden de los pasos (escuchar, mirar, preguntar, responder)
- `App/CamaraGafas.swift`: conexión y fotos con el SDK de Meta
- `App/Oido.swift` y `App/Voz.swift`: micrófono y voz
- `App/Atajos.swift`: Siri y botón de acción
- `Nucleo/`: lo que se envía a Gemini y lo que se entiende de su respuesta, con pruebas
- `project.yml`: configuración de la app

La clave de Gemini se guarda en el llavero del iPhone. No la pongas nunca en el código.
