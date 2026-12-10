# RK S98 Bar

App gratuita y de código abierto para **macOS** que controla la pantalla y las luces del teclado **Royal Kludge RK S98** sin el software oficial (que solo existe para Windows y web).

Vive en la barra de menús (arriba a la derecha) y se encarga de todo sola.

> Proyecto de la comunidad, sin relación con Royal Kludge. Úsalo bajo tu responsabilidad.

## Qué hace

**Pantalla del teclado (320×172)**
- 🕒 Sincroniza la **hora** y el **volumen** del Mac con el teclado.
- 🧭 **Resumen del día**: fecha, el tiempo (actual, máxima y mínima), tu próximo evento del Calendario y los recordatorios de hoy. Se actualiza cada 5, 10, 15, 30 o 60 min, o al momento si cambia algo.
- 🎵 **Música**: canción, artista y portada de lo que suena en Música o Spotify.
- 📅 Próximo evento y ☀️ el tiempo como tarjetas sueltas.
- Contador de subidas para vigilar el desgaste de la memoria de imágenes.

**Luces**
- Efecto, color, brillo y velocidad desde el Mac, con vista previa **animada** del teclado.
- Si cambias las luces con Fn en el propio teclado, la app lo detecta.
- 🔔 **Avisos**: las luces destellan cuando llega una notificación (reglas por app).
- ⏱️ **Pomodoro**: verde mientras trabajas, azul respirando en el descanso.
- 🎨 Luces distintas según la app que uses.
- 🌙 Color propio en modo «No molestar» / Concentración.
- 🔋 Rojo con batería baja y 🟡 amarillo con la CPU a tope.

## Requisitos

- macOS 13 o posterior.
- RK S98 conectado **por cable USB** (VID `258A`, PID `022B`). Probado con la versión ES, firmware 7002. Otras variantes del S98 probablemente funcionen, pero no están probadas.
- Para compilar: las herramientas de línea de comandos de Xcode (`xcode-select --install`).

## Instalación

### Opción 1: descargar
Descarga `RK.S98.Bar.zip` de la sección [Releases](../../releases), descomprímelo y mueve la app a **Aplicaciones**.

La app no está firmada por Apple, así que la primera vez macOS la bloqueará. Ábrela con **clic derecho → Abrir**, o ejecuta:

```bash
xattr -dr com.apple.quarantine "/Applications/RK S98 Bar.app"
```

### Opción 2: compilar
```bash
git clone https://github.com/uSources/rk-s98-bar.git
cd rk-s98-bar
./build.sh
```
`build.sh` compila la app, la copia a `/Applications` y la abre.

## Permisos

macOS pedirá algunos permisos. Solo hace falta el primero; los demás activan funciones opcionales:

| Permiso | Para qué |
|---|---|
| **Monitorización de entrada** | Obligatorio: macOS lo exige para hablar con un teclado USB. La app **no** lee lo que escribes. |
| Accesibilidad | Avisos de notificaciones con las luces. |
| Calendario / Recordatorios | Próximo evento y tareas de hoy en la pantalla. |
| Automatización (Música / Spotify) | Canción y portada de lo que suena. |
| Acceso total al disco | Solo para el color de «No molestar». |

El tiempo viene de [Open-Meteo](https://open-meteo.com) (gratis, sin cuenta). La app no envía ningún otro dato fuera de tu Mac.

## Uso

- Haz clic en el icono del teclado de la barra de menús para abrir el panel.
- Pestañas: **Inicio**, **Luces**, **Pantalla** y **Auto** (avisos, pomodoro, luces por app…).
- Si abres la app otra vez estando en marcha, se abre el panel en una ventana.
- Puedes cerrar el panel: la app sigue funcionando. Para que se abra sola, activa «Abrir al iniciar sesión».

## ¿Desgasta la pantalla?

La pantalla es un LCD: no se «quema» como un OLED. Lo que se desgasta es la memoria donde el teclado guarda la imagen (unas 100.000 escrituras típicas). Con el Resumen cada 15 min son ~30 subidas al día: años de margen. La tarjeta de música es la que más sube (una por canción).

## Cómo funciona (protocolo)

El teclado usa el *feature report* 9 de 520 bytes en su interfaz de configuración:

| Comando | Uso |
|---|---|
| `0x82` | Versión del firmware |
| `0x84` | Leer perfil de luces (128 bytes) |
| `0x0B` | Hora y volumen |
| `0x0C` | Trozos de imagen RGB565 (512 bytes cada uno, con ack `09 0A 06 01`) |
| `0x0D` | Empezar / terminar / cancelar subida (modo en los 2 bits altos del byte 8) |

La pantalla, el reloj y el menú de la rueda los lleva el chip inalámbrico; el chip USB solo reenvía `0x0B`, `0x0C` y `0x0D`. Detalles en `Teclado.swift`.

## Licencia

[MIT](LICENSE): úsalo, modifícalo y compártelo libremente.

---

### English

Free, open-source macOS menu-bar app for the **Royal Kludge RK S98** keyboard: syncs time and volume, shows a daily summary (weather, next event, reminders) or the current song on the keyboard's screen, and controls the lighting (animated preview, notification flashes, pomodoro, per-app colours). USB cable mode, macOS 13+. Build with `./build.sh` or grab the zip from Releases. Not affiliated with Royal Kludge. MIT licensed.
