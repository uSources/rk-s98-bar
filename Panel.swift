// Panel que se abre desde la barra de menús.
import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum Pestana: String, CaseIterable, Identifiable {
    case inicio = "Inicio", luces = "Luces", pantalla = "Pantalla", auto = "Auto"
    var id: String { rawValue }
    var icono: String {
        switch self {
        case .inicio: return "house.fill"
        case .luces: return "lightbulb.max.fill"
        case .pantalla: return "photo.on.rectangle.angled"
        case .auto: return "wand.and.stars"
        }
    }
}

struct Panel: View {
    @ObservedObject var m = Motor.compartido
    @State var pestana = Pestana.inicio

    var body: some View {
        VStack(spacing: 0) {
            cabecera
            Divider().opacity(0.4)
            ScrollView {
                Group {
                    switch pestana {
                    case .inicio: VistaInicio()
                    case .luces: VistaLuces()
                    case .pantalla: VistaPantalla()
                    case .auto: VistaAuto()
                    }
                }
                .padding(16)
            }
            Divider().opacity(0.4)
            barra
        }
        .frame(width: 400, height: 600)
        .background(.ultraThinMaterial)
    }

    var cabecera: some View {
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("RK S98").font(.system(size: 20, weight: .bold, design: .rounded))
                    HStack(spacing: 5) {
                        Circle().fill(m.conectado ? .green : .orange).frame(width: 7, height: 7)
                        Text(m.conectado ? "Conectado · firmware \(m.firmware)" : "Conéctalo por cable")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Menu {
                    Toggle("Abrir al iniciar sesión", isOn: Binding(get: { m.abreAlIniciar }, set: { _ in m.alternarInicioSesion() }))
                    Button("Reconectar") { m.conectar() }
                    Button("Abrir carpeta de datos") { NSWorkspace.shared.open(Motor.carpeta) }
                    Divider()
                    Button("Salir") { m.salir() }
                } label: { Image(systemName: "ellipsis.circle").font(.title3) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            HStack(spacing: 4) {
                ForEach(Pestana.allCases) { p in
                    Button { withAnimation(.snappy(duration: 0.2)) { pestana = p } } label: {
                        VStack(spacing: 3) {
                            Image(systemName: p.icono).font(.system(size: 15, weight: .semibold))
                            Text(p.rawValue).font(.system(size: 10, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 9).fill(pestana == p ? Color.accentColor.opacity(0.2) : .clear))
                        .foregroundStyle(pestana == p ? Color.accentColor : .secondary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
    }

    @ViewBuilder var barra: some View {
        if let s = m.subida {
            HStack(spacing: 10) {
                ProgressView(value: Double(s.pct), total: 100).progressViewStyle(.linear)
                Text("\(s.pct)%").font(.caption.monospacedDigit())
                Button("Cancelar") { m.cancelar() }.controlSize(.small)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .overlay(alignment: .topLeading) {
                Text("Subiendo: \(s.nombre)").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    .padding(.horizontal, 16).offset(y: -2)
            }
        } else if let msg = m.mensaje {
            HStack {
                Image(systemName: "info.circle")
                Text(msg).font(.caption).lineLimit(2)
                Spacer()
                Button { m.mensaje = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
            }
            .foregroundStyle(.secondary).padding(.horizontal, 16).padding(.vertical, 10)
        } else {
            HStack {
                Text(m.capaActiva.map { "Luces: \(nombreCapa($0))" } ?? "Luces: las tuyas")
                Spacer()
                Text(m.enPantalla == nil ? "Pantalla: —" : "Pantalla al día ✓")
            }
            .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.vertical, 10)
        }
    }
}

func nombreCapa(_ c: String) -> String {
    ["aviso": "aviso", "bateria": "batería baja", "cpu": "CPU alta", "pomodoro": "pomodoro",
     "concentracion": "concentración", "app": "app activa"][c] ?? c
}

// MARK: - Piezas

struct Tarjeta<C: View>: View {
    var titulo: String
    var icono: String
    @ViewBuilder var contenido: C
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(titulo, systemImage: icono).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
            contenido
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.08)))
    }
}

struct SelectorColor: View {
    @Binding var color: Int
    var incluirMulti = true
    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<(incluirMulti ? 8 : 7), id: \.self) { i in
                Button { color = i } label: {
                    Circle()
                        .fill(i == 7 ? AnyShapeStyle(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center))
                                     : AnyShapeStyle(SWATCH[i]))
                        .frame(width: 22, height: 22)
                        .overlay(Circle().stroke(Color.primary.opacity(color == i ? 0.9 : 0.15), lineWidth: color == i ? 2.5 : 1).padding(-3))
                }
                .buttonStyle(.plain).help(NOMBRES_COLOR[i])
            }
        }
        .padding(.leading, 3)
    }
}

/// Dibujo del teclado con el color de las luces.
/// Dibujo del teclado que imita en vivo el efecto de luces activo.
struct DibujoTeclado: View {
    var luces: Luces?

    private struct Tecla { let rect: CGRect; let cx: CGFloat; let cy: CGFloat; let i: Int }

    private static let filas: [[CGFloat]] = [
        [1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0.5, 1, 1, 1, 1],
        [1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 0.5, 1, 1, 1, 1],
        [1.5, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1.5, 0.5, 1, 1, 1, 1],
        [1.75, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2.25, 0.5, 1, 1, 1, 1],
        [2.25, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1.75, 1, 0.5, 1, 1, 1, 1],
        [1.25, 1.25, 1.25, 6.25, 1, 1, 1, 1, 1, 1, 0.5, 1, 1],
    ]

    private static func teclas(_ size: CGSize) -> [Tecla] {
        let u = size.width / 19.5, alto = size.height / CGFloat(filas.count)
        var out: [Tecla] = []
        for (fi, fila) in filas.enumerated() {
            var x: CGFloat = 0
            for w in fila {
                defer { x += w * u }
                if w == 0.5 { continue }
                let r = CGRect(x: x + 1.5, y: CGFloat(fi) * alto + 1.5, width: w * u - 3, height: alto - 3)
                out.append(Tecla(rect: r, cx: r.midX / size.width, cy: r.midY / size.height, i: out.count))
            }
        }
        return out
    }

    /// Número pseudoaleatorio estable en [0, 1).
    private static func azar(_ a: Int, _ b: Int) -> Double {
        var h = UInt64(bitPattern: Int64(a &* 73856093 ^ b &* 19349663))
        h ^= h >> 33; h &*= 0xff51afd7ed558ccd; h ^= h >> 33
        return Double(h % 10_000) / 10_000
    }

    /// Color (tono, o nil si es el color elegido) e intensidad 0…1 de una tecla.
    private static func pixel(_ k: Tecla, _ l: Luces, _ t: Double, _ n: Int) -> (hue: Double?, v: Double) {
        let x = Double(k.cx), y = Double(k.cy)
        let dx = (x - 0.5) * 3.4, dy = y - 0.5
        let dist = (dx * dx + dy * dy).squareRoot()
        let ang = atan2(dy, dx) / (2 * .pi) + 0.5
        func frac(_ v: Double) -> Double { v - floor(v) }
        // Para efectos de un solo color con "Multicolor", el tono va cambiando por tecla.
        let multi: Double? = l.color == 7 ? frac(x * 0.8 + t * 0.05) : nil
        switch l.efecto {
        case 1: return (multi, 1)
        case 2: return (multi, 0.15 + 0.85 * (0.5 - 0.5 * cos(t * 1.6)))
        case 3: return (frac(x - t * 0.25), 1)
        case 4: // Destello: todo el teclado parpadea
            return (multi ?? nil, frac(t * 0.8) < 0.18 ? 1 : 0.08)
        case 5: // Gotas de lluvia: caen por columnas
            let col = Int(x * 19), fase = azar(col, 7)
            let gota = frac(t * 0.45 + fase)
            let d = abs(y - gota)
            return (multi ?? (l.color == 7 ? azar(col, 3) : nil), max(0.05, 1 - d * 5))
        case 6: return (frac(ang + t * 0.2), 1)
        case 7: // Ondas desde el centro
            return (multi, 0.1 + 0.9 * max(0, cos((dist - t * 0.6) * 9)))
        case 8: // Estrellas: teclas sueltas se encienden y se apagan
            let ciclo = Int(t * 0.7 + azar(k.i, 1) * 10)
            let on = azar(k.i, ciclo) < 0.22
            let f = frac(t * 0.7 + azar(k.i, 1) * 10)
            return (multi ?? (l.color == 7 ? azar(k.i, ciclo + 5) : nil), on ? sin(f * .pi) : 0.05)
        case 9: // Estela: una franja recorre las filas dejando rastro
            let pos = frac(t * 0.35)
            let d = frac(pos - x)
            return (multi, max(0.05, 1 - d * 3.5))
        case 10: // Serpiente: recorre las teclas en zigzag
            let fila = Int(y * 6), orden = Double(fila) + (fila % 2 == 0 ? x : 1 - x)
            let cab = frac(t * 0.12) * 6
            let d = cab - orden
            return (multi, d >= 0 && d < 0.6 ? 1 - d / 0.6 : 0.05)
        case 11: return (frac(t * 0.08), 0.35 + 0.65 * (0.5 - 0.5 * cos(t * 2)))
        case 12: // Reactivo: pulsaciones simuladas
            let paso = Int(t * 4)
            var v = 0.05
            for j in 0..<6 {
                let p = paso - j
                if Int(azar(p, 11) * Double(n)) == k.i { v = max(v, 1 - Double(j) / 6 - frac(t * 4) / 6) }
            }
            return (multi, v)
        case 13: return (multi, 0.1 + 0.9 * (0.5 + 0.5 * sin((x * 2 - t * 0.5) * 2 * .pi)))
        case 14: // Barrido lateral de ida y vuelta
            let pos = 0.5 - 0.5 * cos(t * 1.1)
            return (multi, max(0.05, 1 - abs(x - pos) * 6))
        case 15: return (frac(ang * 2 - t * 0.25), 1)
        case 16: return (frac(y * 0.6 - t * 0.25), 1)
        case 17: // Florecer: círculos que crecen desde el centro
            let r = frac(t * 0.3) * 2
            return (multi ?? frac(t * 0.3), max(0.05, 1 - abs(dist - r) * 5))
        default: return (nil, 0)
        }
    }

    var body: some View {
        let apagado = luces == nil || luces?.efecto == 0
        let brillo = Double(luces?.brillo ?? 0) / 20
        TimelineView(.animation(minimumInterval: 1 / 30, paused: apagado)) { tl in
            Canvas { ctx, size in
                let lista = Self.teclas(size)
                guard let l = luces, !apagado else {
                    for k in lista { ctx.fill(Path(roundedRect: k.rect, cornerRadius: 3), with: .color(.gray.opacity(0.25))) }
                    return
                }
                // Velocidad 0…4 del teclado → multiplicador de tiempo.
                let t = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000)
                    * [0.35, 0.6, 1, 1.5, 2.2][max(0, min(4, l.velocidad))]
                let base = SWATCH[min(6, l.color)]
                for k in lista {
                    let px = Self.pixel(k, l, t, lista.count)
                    let c = px.hue.map { Color(hue: $0, saturation: 0.85, brightness: 1) } ?? base
                    let op = (0.1 + 0.9 * brillo) * max(0, min(1, px.v))
                    let ruta = Path(roundedRect: k.rect, cornerRadius: 3)
                    ctx.fill(ruta, with: .color(.gray.opacity(0.12)))
                    ctx.fill(ruta, with: .color(c.opacity(op)))
                }
            }
        }
        .frame(height: 92)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.85)))
        .shadow(color: apagado ? .clear : (luces?.color == 7 || EFECTOS_COLOR_FIJO.contains(luces?.efecto ?? 0) ? .purple : SWATCH[min(6, luces?.color ?? 6)]).opacity(0.5 * brillo), radius: 14)
    }
}

struct MarcoPantalla<C: View>: View {
    @ViewBuilder var contenido: C
    var body: some View {
        contenido
            .frame(width: TAM_PANTALLA.width, height: TAM_PANTALLA.height)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.black))
            .frame(maxWidth: .infinity)
    }
}

// MARK: - Inicio

struct VistaInicio: View {
    @ObservedObject var m = Motor.compartido
    var body: some View {
        VStack(spacing: 12) {
            DibujoTeclado(luces: m.lucesMostradas)
            HStack(spacing: 10) {
                accion("speaker.wave.2.fill", "Volumen", m.ajustes.volumen) { m.ajustes.volumen.toggle() }
                accion("bell.badge.fill", "Avisos", m.ajustes.avisosLuces) { m.ajustes.avisosLuces.toggle() }
                accion("timer", m.textoPomodoro ?? "Pomodoro", m.pomodoro != .parado) { m.alternarPomodoro() }
                accion("clock.arrow.circlepath", "Hora", false) { m.sincronizarHora() }
            }
            Tarjeta(titulo: "Ahora en la pantalla", icono: "display") {
                if let t = m.tarjetaActual() {
                    MarcoPantalla { if let img = t.2() { Image(decorative: img, scale: 1) } }
                    HStack(spacing: 8) {
                        Text(t.1).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if m.ajustes.tarjetaResumen {
                            Text("Cada").font(.caption)
                            Picker("", selection: $m.ajustes.resumenMinutos) {
                                ForEach([5, 10, 15, 30, 60], id: \.self) { Text("\($0) min").tag($0) }
                            }
                            .labelsHidden().fixedSize().controlSize(.small)
                        }
                        Button { m.actualizarYa() } label: { Image(systemName: "arrow.clockwise") }
                            .controlSize(.small).help("Actualizar ahora")
                            .disabled(!m.conectado || m.subida != nil)
                    }
                    Text("Subidas hoy: \(m.subidasHoy) · en total: \(m.subidasTotal)")
                        .font(.caption2).foregroundStyle(.tertiary)
                        .help("Cada subida reescribe la memoria donde el teclado guarda la imagen. Ese tipo de memoria suele aguantar unas 100.000 escrituras.")
                } else {
                    Text("Activa alguna tarjeta en Pantalla (música, calendario o tiempo).")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            if let a = m.ultimoAviso {
                Tarjeta(titulo: "Último aviso", icono: "bell") {
                    Text(a.app.isEmpty ? a.titulo : "\(a.app): \(a.titulo)").font(.callout.bold()).lineLimit(1)
                    if !a.cuerpo.isEmpty { Text(a.cuerpo).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                }
            }
        }
    }

    func accion(_ icono: String, _ t: String, _ on: Bool, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            VStack(spacing: 6) {
                Image(systemName: icono).font(.system(size: 18, weight: .semibold))
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(on ? Color.accentColor : Color.primary.opacity(0.08)))
                    .foregroundStyle(on ? .white : .primary)
                Text(t).font(.system(size: 11, weight: .medium)).monospacedDigit().lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Luces

struct VistaLuces: View {
    @ObservedObject var m = Motor.compartido
    var body: some View {
        let l = m.lucesBase
        VStack(spacing: 12) {
            DibujoTeclado(luces: l)
            if let c = m.capaActiva {
                Label("Ahora mandan las luces automáticas (\(nombreCapa(c))). Tus cambios se verán cuando terminen.",
                      systemImage: "wand.and.stars").font(.caption).foregroundStyle(.orange)
            }
            Tarjeta(titulo: "Efecto", icono: "sparkles") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(EFECTOS, id: \.0) { (i, nombre) in
                        Button { m.cambiarLucesBase { $0.efecto = i } } label: {
                            Text(nombre).font(.system(size: 11, weight: .medium)).lineLimit(1)
                                .frame(maxWidth: .infinity).padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 8)
                                    .fill(l?.efecto == i ? Color.accentColor : Color.primary.opacity(0.06)))
                                .foregroundStyle(l?.efecto == i ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .disabled(m.base == nil)
            Tarjeta(titulo: "Color", icono: "paintpalette.fill") {
                SelectorColor(color: Binding(get: { l?.color ?? 0 }, set: { v in m.cambiarLucesBase { $0.color = v } }))
                    .disabled(l.map { $0.efecto == 0 || EFECTOS_COLOR_FIJO.contains($0.efecto) } ?? true)
                if let l, EFECTOS_COLOR_FIJO.contains(l.efecto) {
                    Text("Este efecto usa sus propios colores.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Tarjeta(titulo: "Brillo y velocidad", icono: "slider.horizontal.3") {
                HStack {
                    Image(systemName: "sun.min")
                    Slider(value: Binding(get: { Double(l?.brillo ?? 0) },
                                          set: { v in m.cambiarLucesBase { $0.brillo = Int(v.rounded()) } }), in: 1...20)
                    Image(systemName: "sun.max.fill")
                }
                HStack {
                    Image(systemName: "tortoise")
                    Slider(value: Binding(get: { Double(l?.velocidad ?? 0) },
                                          set: { v in m.cambiarLucesBase { $0.velocidad = Int(v.rounded()) } }), in: 0...4, step: 1)
                    Image(systemName: "hare")
                }
                .disabled((l?.efecto ?? 0) <= 1)
            }
            .disabled(m.base == nil || l?.efecto == 0)
        }
    }
}

// MARK: - Pantalla

struct VistaPantalla: View {
    @ObservedObject var m = Motor.compartido

    var body: some View {
        VStack(spacing: 12) { tarjetas }
    }

    var tarjetas: some View {
        Tarjeta(titulo: "Qué mostrar (por prioridad)", icono: "rectangle.stack") {
            Toggle("🎵  Canción que suena (Música / Spotify)", isOn: $m.ajustes.tarjetaMusica)
            Toggle("🧭  Resumen: tu día + el tiempo", isOn: $m.ajustes.tarjetaResumen)
            if m.ajustes.tarjetaResumen {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Actualizar cada")
                        Picker("", selection: $m.ajustes.resumenMinutos) {
                            ForEach([5, 10, 15, 30, 60], id: \.self) { Text("\($0) min").tag($0) }
                        }.labelsHidden().fixedSize()
                    }
                    if !m.calendario.permiso {
                        Button("Incluir mi calendario") {
                            m.calendario.pedirPermiso { ok in if ok { m.evento = m.calendario.proximo() } }
                        }
                    }
                    if !m.calendario.permisoRecordatorios {
                        Button("Incluir mis recordatorios") {
                            m.calendario.pedirPermisoRecordatorios { ok in if ok { m.actualizarTareas() } }
                        }
                    }
                    Text("También se actualiza al momento si cambian tus eventos o tareas.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.leading, 26)
            }
            Toggle("📅  Próximo evento del calendario", isOn: Binding(
                get: { m.ajustes.tarjetaCalendario && m.calendario.permiso },
                set: { v in
                    if v && !m.calendario.permiso {
                        m.calendario.pedirPermiso { ok in
                            m.ajustes.tarjetaCalendario = ok
                            if ok { m.evento = m.calendario.proximo(); m.refrescarTarjeta() }
                        }
                    } else { m.ajustes.tarjetaCalendario = v }
                }))
            Toggle("☀️  El tiempo", isOn: $m.ajustes.tarjetaTiempo)
            if m.ajustes.tarjetaResumen {
                Text("Con el Resumen activado, el evento y el tiempo ya salen dentro de él.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Text("Ciudad")
                TextField("Madrid", text: $m.ajustes.ciudad).textFieldStyle(.roundedBorder)
                    .onSubmit { m.actualizarTiempo() }
            }
            .disabled(!m.ajustes.tarjetaTiempo && !m.ajustes.tarjetaResumen)
            if let t = m.tarjetaActual(), let img = t.2() {
                MarcoPantalla { Image(decorative: img, scale: 1) }
                Text("Vista previa de lo que verás en el teclado.").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Aún no hay nada que mostrar: pon música, espera a un evento o activa el tiempo.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

}

// MARK: - Automático

struct VistaAuto: View {
    @ObservedObject var m = Motor.compartido
    var body: some View {
        VStack(spacing: 12) {
            Tarjeta(titulo: "Luces con cada notificación", icono: "bell.and.waves.left.and.right") {
                Toggle("Activado", isOn: $m.ajustes.avisosLuces)
                Text("Necesita permiso de Accesibilidad (macOS lo pide la primera vez).")
                    .font(.caption).foregroundStyle(.secondary)
                EditorReglas(reglas: $m.ajustes.reglasAvisos, placeholder: "App o palabra")
                Button("Probar") { m.destello(color: m.ajustes.colorAvisoPorDefecto) }
                    .disabled(!m.conectado)
                HStack {
                    Text("Resto de avisos")
                    Spacer()
                    SelectorColor(color: $m.ajustes.colorAvisoPorDefecto, incluirMulti: false).scaleEffect(0.85)
                }
            }
            Tarjeta(titulo: "Pomodoro", icono: "timer") {
                HStack {
                    Stepper("Trabajo \(m.ajustes.pomodoroTrabajo) min", value: $m.ajustes.pomodoroTrabajo, in: 5...90, step: 5)
                    Spacer()
                    Stepper("Descanso \(m.ajustes.pomodoroDescanso) min", value: $m.ajustes.pomodoroDescanso, in: 1...30)
                }
                HStack {
                    Button(m.pomodoro == .parado ? "Empezar" : "Parar") { m.alternarPomodoro() }
                        .buttonStyle(.borderedProminent)
                    if let t = m.textoPomodoro {
                        Text(t).font(.title3.monospacedDigit().bold())
                        if case .descanso = m.pomodoro { Text("descanso").foregroundStyle(.blue) } else { Text("a currar").foregroundStyle(.green) }
                    }
                }
                Text("Verde fijo mientras trabajas, azul respirando en el descanso.").font(.caption).foregroundStyle(.secondary)
            }
            Tarjeta(titulo: "Luces según la app que usas", icono: "macwindow") {
                Toggle("Activado", isOn: $m.ajustes.lucesPorApp)
                EditorReglas(reglas: $m.ajustes.reglasApps, placeholder: "Nombre de la app")
            }
            Tarjeta(titulo: "Modo concentración", icono: "moon.fill") {
                Toggle("Cambiar las luces con «No molestar» / Concentración", isOn: $m.ajustes.concentracion)
                HStack { Text("Color"); Spacer(); SelectorColor(color: $m.ajustes.colorConcentracion, incluirMulti: false).scaleEffect(0.85) }
                if m.ajustes.concentracion && !m.concentracionLegible {
                    Text("macOS no deja leer el estado. Dale «Acceso total al disco» a RK S98 Bar en Privacidad y seguridad.")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            Tarjeta(titulo: "Alertas del sistema", icono: "exclamationmark.triangle.fill") {
                Toggle("Rojo si la batería baja del 15 %", isOn: $m.ajustes.alertaBateria)
                Toggle("Amarillo si la CPU va a tope 10 s", isOn: $m.ajustes.alertaCPU)
            }
            Text("Si se juntan varias cosas manda: aviso > batería > CPU > pomodoro > concentración > app.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct EditorReglas: View {
    @Binding var reglas: [Regla]
    var placeholder: String
    var body: some View {
        VStack(spacing: 6) {
            ForEach($reglas) { $r in
                HStack(spacing: 8) {
                    TextField(placeholder, text: $r.contiene).textFieldStyle(.roundedBorder).frame(width: 120)
                    SelectorColor(color: $r.color, incluirMulti: false).scaleEffect(0.8).frame(width: 190, alignment: .leading)
                    Button { reglas.removeAll { $0.id == r.id } } label: { Image(systemName: "minus.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            Button { reglas.append(Regla(contiene: "", color: 6)) } label: { Label("Añadir", systemImage: "plus") }
                .buttonStyle(.plain).foregroundStyle(Color.accentColor).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
