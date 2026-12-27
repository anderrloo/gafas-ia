# Gafas IA

App de iPhone para gafas Ray-Ban Meta: preguntas en voz alta, las gafas sacan una foto y Gemini te contesta al oído. Puede usar herramientas del móvil: memoria, calendario, mapas, temporizadores, medicamentos (CIMA), autobuses de Vitoria y más. La lista de las cien cosas que puedes pedir está en la pestaña **Ideas**.

## Tres formas de hablarle

- **Preguntar**: una pregunta y una respuesta
- **Conversación**: sigue escuchando hasta que digas «adiós» o te calles
- **Manos libres**: espera a que digas «oye gafas», también con el móvil bloqueado

## Instalar

1. En la pestaña **Actions**, abre la última compilación en verde y descarga **GafasIA**. Descomprime el zip.
2. En Windows, abre Sideloadly con el iPhone conectado por cable, arrastra `GafasIA.ipa` y pulsa Start.
3. En el iPhone: Ajustes > General > VPN y gestión de dispositivos, y confía en tu Apple ID.
4. En el iPhone: Ajustes > Privacidad y seguridad > Modo de desarrollador, y reinicia.
5. En la app: Ajustes, vincula las gafas y pega la clave de Gemini.

Con un Apple ID gratuito la app caduca a los 7 días y hay que volver a firmarla. Reinstalar encima, sin borrar la app, conserva tus datos.

## Archivos

- `App/Asistente.swift`: el orden de los pasos y la conversación con la IA
- `App/Herramientero.swift`: lo que hace cada herramienta
- `App/CamaraGafas.swift`: conexión y fotos con el SDK de Meta
- `App/Oido.swift` y `App/Voz.swift`: micrófono y voz
- `App/Almacen.swift`: la memoria, guardada en el iPhone
- `Nucleo/Sources/Nucleo/Modo.swift`: modos, botones e instrucciones para la IA. Para cambiar cómo se comporta, empieza por aquí
- `Nucleo/Sources/Nucleo/Herramientas.swift`: cómo se le explica cada herramienta a la IA
- `Nucleo/Tests`: pruebas automáticas
- `project.yml`: configuración y permisos

La clave de Gemini se guarda en el llavero del iPhone. No la pongas nunca en el código.

Datos: AEMPS (CIMA), Ayuntamiento de Vitoria-Gasteiz (Tuvisa, CC BY), Open Food Facts (ODbL), Open-Meteo (CC BY), Wikipedia (CC BY-SA) y Banco Central Europeo a través de Frankfurter.
