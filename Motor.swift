// Cerebro de la app: conexión, volumen y hora, capas de luces y cola de la pantalla.
import SwiftUI
import AppKit
import CoreAudio
import AudioToolbox
import ServiceManagement
import ImageIO
import IOKit.hid

/// Registro sencillo en ~/Library/Application Support/RK S98 Bar/registro.txt
func registrar(_ s: String) {
    let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("RK S98 Bar/registro.txt")
    let linea = "\(Date()) \(s)\n"
    if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(linea.utf8)); try? h.close() }
    else { try? linea.write(to: url, atomically: true, encoding: .utf8) }
}

// MARK: - Ajustes guardados

struct Regla: Codable, Identifiable, Equatable {
    var id = UUID()
    var contiene: String
    var color: Int
}


struct Ajustes: Codable, Equatable {
    var volumen = true
    // Avisos
    var avisosLuces = false
    var avisoSegundosLuces = 4.0
    var reglasAvisos: [Regla] = [
        .init(contiene: "WhatsApp", color: 1), .init(contiene: "Mensajes", color: 2),
        .init(contiene: "Discord", color: 4), .init(contiene: "Telegram", color: 5),
        .init(contiene: "Mail", color: 0), .init(contiene: "Calendario", color: 3),
    ]
    var colorAvisoPorDefecto = 6
    // Luces automáticas
    var lucesPorApp = false
    var reglasApps: [Regla] = [
        .init(contiene: "Code", color: 2), .init(contiene: "Xcode", color: 2),
        .init(contiene: "Spotify", color: 1), .init(contiene: "Safari", color: 5),
        .init(contiene: "Discord", color: 4), .init(contiene: "Steam", color: 0),
    ]
    var concentracion = false
    var colorConcentracion = 2
    var alertaBateria = false
    var alertaCPU = false
    var pomodoroTrabajo = 25
    var pomodoroDescanso = 5
    // Pantalla
    var tarjetaMusica = true
    var tarjetaCalendario = true
    var tarjetaTiempo = true
    var tarjetaResumen = true
    var resumenMinutos = 15
    var ciudad = "Madrid"
}

let NOMBRES_COLOR = ["Rojo", "Verde", "Azul", "Amarillo", "Rosa", "Cian", "Blanco", "Multicolor"]
let SWATCH: [Color] = [Color(hex: 0xFF3B30), Color(hex: 0x34C759), Color(hex: 0x0A84FF), Color(hex: 0xFFD60A),
                       Color(hex: 0xFF5FD2), Color(hex: 0x40E0FF), .white, .purple]

/// Algo que se puede mostrar en la pantalla del teclado.
struct Contenido {
    var id: String              // para saber si ya está en pantalla
    var nombre: String
    var frames: [[UInt8]]
    var retardo: Int
}

enum FasePomodoro: Equatable { case parado, trabajo(fin: Date), descanso(fin: Date) }

// MARK: - Motor

@MainActor
final class Motor: ObservableObject {
    static let compartido = Motor()

    let teclado = Teclado()
    let vigilante = VigilanteNotificaciones()
    let calendario = FuenteCalendario()
    let musica = FuenteMusica()
    let sistema = FuenteSistema()

    // Estado visible
    @Published var conectado = false
    @Published var firmware = "?"
    @Published var base: [UInt8]?                 // perfil de luces elegido por ti
    @Published var mostrado: [UInt8]?             // perfil que tiene ahora el teclado
    @Published var capaActiva: String?            // qué capa automática manda ahora
    @Published var subida: (nombre: String, pct: Int)?
    @Published var mensaje: String?
    @Published var enPantalla: String?
    @Published var pomodoro = FasePomodoro.parado
    @Published var tiempo: Tiempo?
    @Published var evento: Evento?
    @Published var cancion: Cancion?
    @Published var tareas: [String] = []
    @Published var cpuUso: Int?
    @Published var concentracionLegible = true
    @Published var ultimoAviso: Aviso?
    @Published var ajustes: Ajustes { didSet { if ajustes != oldValue { guardar(); ajustesCambiados(oldValue) } } }

    // Interno
    private var ultimoVolumen: Int?
    private var ultimoEnvioEstado = Date.distantPast
    private var conectando = false
    private var ultimoIntentoConexion = Date.distantPast
    private var ultimoFallo: String?
    private var capas: [String: (prioridad: Int, luces: Luces)] = [:]
    private var escribiendoLuces = false
    private var ultimaEscrituraLuces = Date.distantPast
    private var quitarAvisoLuces: DispatchWorkItem?
    private var cancelarSubida = false
    private var ultimaSubidaAuto = Date.distantPast
    private var cpuAlta = 0

    static var carpeta: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RK S98 Bar", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    init() {
        // Mezcla lo guardado sobre los valores por defecto (así los ajustes nuevos no rompen nada).
        var a = Ajustes()
        if let d = try? Data(contentsOf: Motor.carpeta.appendingPathComponent("ajustes.json")),
           let guardado = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           var base = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(a))) as? [String: Any] {
            base.merge(guardado) { _, nuevo in nuevo }
            if let m = try? JSONSerialization.data(withJSONObject: base),
               let dec = try? JSONDecoder().decode(Ajustes.self, from: m) { a = dec }
        }
        ajustes = a
    }

    func arrancar() {
        vigilante.alLlegar = { [weak self] a in self?.avisoRecibido(a) }
        if ajustes.avisosLuces { activarVigilante(preguntar: false) }
        musica.alCambiar = { [weak self] c in self?.cancion = c; self?.refrescarTarjeta() }
        musica.empezar()
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.appActiva(app?.localizedName ?? "") }
        }
        conectar()
        Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.ticRapido() }
        }
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.ticLento() }
        }
        Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.actualizarTiempo() }
        }
        if calendario.permiso { evento = calendario.proximo() }
        actualizarTiempo()
        actualizarTareas()
        _ = sistema.cpu()
    }

    func salir() {
        capas.removeAll()
        if let b = base, mostrado != b { try? teclado.escribirPerfil(b) }
        cancelarSubida = true
        NSApp.terminate(nil)
    }

    private func guardar() {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted]
        try? e.encode(ajustes).write(to: Motor.carpeta.appendingPathComponent("ajustes.json"))
    }

    private func ajustesCambiados(_ antes: Ajustes) {
        let vig = ajustes.avisosLuces
        if vig != antes.avisosLuces {
            if vig { activarVigilante(preguntar: true) } else { vigilante.parar() }
        }
        if !ajustes.volumen && antes.volumen { ultimoVolumen = nil }
        if !ajustes.lucesPorApp { quitarCapa("app") }
        else if !antes.lucesPorApp { appActiva(NSWorkspace.shared.frontmostApplication?.localizedName ?? "") }
        if !ajustes.concentracion { quitarCapa("concentracion") }
        if !ajustes.alertaBateria { quitarCapa("bateria") }
        if !ajustes.alertaCPU { quitarCapa("cpu") }
        if ajustes.ciudad != antes.ciudad || (ajustes.tarjetaTiempo && !antes.tarjetaTiempo)
            || (ajustes.tarjetaResumen && !antes.tarjetaResumen) { actualizarTiempo() }
        if ajustes.tarjetaMusica != antes.tarjetaMusica
            || ajustes.tarjetaCalendario != antes.tarjetaCalendario || ajustes.tarjetaTiempo != antes.tarjetaTiempo
            || ajustes.tarjetaResumen != antes.tarjetaResumen || ajustes.resumenMinutos != antes.resumenMinutos {
            ultimaSubidaAuto = .distantPast
            refrescarTarjeta()
        }
    }

    // MARK: Conexión, volumen y hora

    /// Único sitio que marca el teclado como conectado.
    func conectar(pedirPermiso: Bool = true) {
        guard !conectando else { return }
        conectando = true
        ultimoIntentoConexion = Date()
        // macOS exige "Monitorización de entrada" para abrir un teclado USB.
        if pedirPermiso, IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) != kIOHIDAccessTypeGranted {
            _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        }
        teclado.cola.async { [teclado] in
            var fw: String?, p: [UInt8]?, fallo: String?
            do { fw = try teclado.firmware(); p = try teclado.leerPerfil() }
            catch { fallo = error.localizedDescription }
            DispatchQueue.main.async {
                self.conectando = false
                // Un mismo fallo repetido se anota y se avisa solo la primera vez.
                let repetido = fw == nil && !pedirPermiso && fallo == self.ultimoFallo
                self.ultimoFallo = fallo
                guard !repetido else { return }
                registrar("conectar: fw=\(fw ?? "-") perfil=\(p != nil) fallo=\(fallo ?? "-") acceso=\(IOHIDCheckAccess(kIOHIDRequestTypeListenEvent).rawValue)")
                self.conectado = fw != nil
                self.firmware = fw ?? "?"
                if let p { self.base = self.base ?? p; self.mostrado = p }
                if fw == nil {
                    self.mensaje = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) != kIOHIDAccessTypeGranted
                        ? "Falta el permiso «Monitorización de entrada» para RK S98 Bar (Privacidad y seguridad)."
                        : fallo
                }
                self.ultimoEnvioEstado = .distantPast
                self.recalcularLuces()
                self.siguientePantalla()
            }
        }
    }

    private func ticRapido() {
        if case .trabajo(let fin) = pomodoro, Date() >= fin { cambiarPomodoro(.descanso(fin: Date().addingTimeInterval(Double(ajustes.pomodoroDescanso) * 60))) }
        if case .descanso(let fin) = pomodoro, Date() >= fin { cambiarPomodoro(.trabajo(fin: Date().addingTimeInterval(Double(ajustes.pomodoroTrabajo) * 60))) }
        guard subida == nil, !conectando else { return }
        guard conectado else {
            if Date().timeIntervalSince(ultimoIntentoConexion) > 5 { conectar(pedirPermiso: false) }
            return
        }
        leerLucesDelTeclado()
        let v = ajustes.volumen ? (volumenMac() ?? ultimoVolumen ?? 0) : 0
        let cambio = ajustes.volumen && v != ultimoVolumen
        guard cambio || Date().timeIntervalSince(ultimoEnvioEstado) > 600 else { return }
        ultimoEnvioEstado = Date()
        ultimoVolumen = v
        teclado.cola.async { [teclado] in
            let ok = (try? teclado.estadoPantalla(volumen: v)) != nil
            DispatchQueue.main.async {
                guard !ok else { return }
                self.conectado = false
                self.ultimoVolumen = nil
                self.conectar(pedirPermiso: false)
            }
        }
    }

    func sincronizarHora() { ultimoEnvioEstado = .distantPast; ultimoVolumen = nil }

    private func ticLento() {
        // Concentración
        if ajustes.concentracion {
            let a = FuenteConcentracion.activa()
            concentracionLegible = a != nil
            if a == true { ponerCapa("concentracion", 50, Luces(efecto: 2, brillo: 10, velocidad: 0, color: ajustes.colorConcentracion)) }
            else { quitarCapa("concentracion") }
        }
        // Batería
        if ajustes.alertaBateria, let (pct, cargando) = sistema.bateria() {
            if pct <= 15 && !cargando { ponerCapa("bateria", 80, Luces(efecto: 2, brillo: 20, velocidad: 4, color: 0)) }
            else { quitarCapa("bateria") }
        }
        // CPU: 5 lecturas seguidas (10 s) por encima del 90 %
        let cpuAhora = sistema.cpu()
        if let c = cpuAhora { cpuUso = cpuUso.map { ($0 * 3 + c) / 4 } ?? c }   // media suave
        if ajustes.alertaCPU, let c = cpuAhora {
            cpuAlta = c >= 90 ? cpuAlta + 1 : (c < 70 ? 0 : cpuAlta)
            if cpuAlta >= 5 { ponerCapa("cpu", 70, Luces(efecto: 2, brillo: 20, velocidad: 4, color: 3)) }
            else if cpuAlta == 0 { quitarCapa("cpu") }
        }
        // Calendario y recordatorios cada ~minuto
        if Int(Date().timeIntervalSince1970) % 60 < 2 {
            if calendario.permiso {
                let e = calendario.proximo()
                if e != evento { evento = e }
            }
            actualizarTareas()
            siguientePantalla()          // por si toca refrescar el resumen
        }
    }

    // MARK: Luces (capas)

    var lucesBase: Luces? { base.map(Teclado.luces(de:)) }
    var lucesMostradas: Luces? { mostrado.map(Teclado.luces(de:)) }

    func cambiarLucesBase(_ cambio: (inout Luces) -> Void) {
        guard let b = base else { return }
        var l = Teclado.luces(de: b)
        cambio(&l)
        if l.efecto != 0 && l.brillo == 0 { l.brillo = 20 }
        base = Teclado.aplicar(l, a: b)
        recalcularLuces()
    }

    func ponerCapa(_ nombre: String, _ prioridad: Int, _ l: Luces) {
        if let c = capas[nombre], c.luces == l, c.prioridad == prioridad { return }
        capas[nombre] = (prioridad, l)
        recalcularLuces()
    }

    func quitarCapa(_ nombre: String) {
        guard capas.removeValue(forKey: nombre) != nil else { return }
        recalcularLuces()
    }

    private var ultimaLecturaLuces = Date.distantPast
    private var leyendoLuces = false

    /// Cada 5 s lee (solo lectura) las luces del teclado, por si se cambiaron con Fn en el propio teclado.
    private func leerLucesDelTeclado() {
        guard conectado, !leyendoLuces, !escribiendoLuces, capas.isEmpty,
              Date().timeIntervalSince(ultimaLecturaLuces) > 5,
              Date().timeIntervalSince(ultimaEscrituraLuces) > 3 else { return }
        leyendoLuces = true
        ultimaLecturaLuces = Date()
        teclado.cola.async { [teclado] in
            let p = try? teclado.leerPerfil()
            DispatchQueue.main.async {
                self.leyendoLuces = false
                guard let p, !self.escribiendoLuces, self.capas.isEmpty, p != self.mostrado else { return }
                self.mostrado = p
                self.base = p
            }
        }
    }

    private func recalcularLuces() {
        guard let b = base else { return }
        let top = capas.max { $0.value.prioridad < $1.value.prioridad }
        capaActiva = top?.key
        let deseado = top.map { Teclado.aplicar($0.value.luces, a: b) } ?? b
        guard conectado, deseado != mostrado, !escribiendoLuces, subida == nil else { return }
        // Como mucho una escritura cada 1,2 s; si llega antes, se reintenta con lo último.
        let espera = 1.2 - Date().timeIntervalSince(ultimaEscrituraLuces)
        if espera > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + espera) { self.recalcularLuces() }
            return
        }
        escribiendoLuces = true
        ultimaEscrituraLuces = Date()
        teclado.cola.async { [teclado] in
            var err: Error?
            do { try teclado.escribirPerfil(deseado) } catch { err = error }
            DispatchQueue.main.async {
                self.escribiendoLuces = false
                if let err { self.mensaje = err.localizedDescription } else { self.mostrado = deseado }
                self.recalcularLuces()          // por si algo cambió mientras tanto
            }
        }
    }

    private func appActiva(_ nombre: String) {
        guard ajustes.lucesPorApp else { return }
        if let r = ajustes.reglasApps.first(where: { !$0.contiene.isEmpty && nombre.localizedCaseInsensitiveContains($0.contiene) }) {
            ponerCapa("app", 40, Luces(efecto: 1, brillo: 16, velocidad: 2, color: r.color))
        } else {
            quitarCapa("app")
        }
    }

    // MARK: Pomodoro

    func alternarPomodoro() {
        if pomodoro == .parado { cambiarPomodoro(.trabajo(fin: Date().addingTimeInterval(Double(ajustes.pomodoroTrabajo) * 60))) }
        else { cambiarPomodoro(.parado) }
    }

    private func cambiarPomodoro(_ f: FasePomodoro) {
        let antes = pomodoro
        pomodoro = f
        switch f {
        case .parado: quitarCapa("pomodoro")
        case .trabajo: ponerCapa("pomodoro", 60, Luces(efecto: 1, brillo: 12, velocidad: 2, color: 1))
        case .descanso: ponerCapa("pomodoro", 60, Luces(efecto: 2, brillo: 16, velocidad: 1, color: 2))
        }
        if antes != .parado && f != .parado { NSSound(named: "Glass")?.play() }
    }

    var textoPomodoro: String? {
        let fin: Date
        switch pomodoro {
        case .parado: return nil
        case .trabajo(let f), .descanso(let f): fin = f
        }
        let s = max(0, Int(fin.timeIntervalSinceNow))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: Avisos

    func activarVigilante(preguntar: Bool) {
        if VigilanteNotificaciones.tienePermiso(preguntar: preguntar) {
            vigilante.empezar()
            mensaje = nil
        } else {
            mensaje = "Falta el permiso de Accesibilidad para leer los avisos. Dáselo y vuelve a activarlos."
        }
    }

    func colorPara(_ a: Aviso) -> Int {
        ajustes.reglasAvisos.first { !$0.contiene.isEmpty && a.texto.localizedCaseInsensitiveContains($0.contiene) }?.color
            ?? ajustes.colorAvisoPorDefecto
    }

    func avisoRecibido(_ a: Aviso) {
        ultimoAviso = a
        if ajustes.avisosLuces { destello(color: colorPara(a)) }
    }

    func destello(color: Int) {
        ponerCapa("aviso", 100, Luces(efecto: 2, brillo: 20, velocidad: 3, color: color))
        quitarAvisoLuces?.cancel()
        let t = DispatchWorkItem { [weak self] in self?.quitarCapa("aviso") }
        quitarAvisoLuces = t
        DispatchQueue.main.asyncAfter(deadline: .now() + max(1, ajustes.avisoSegundosLuces), execute: t)
    }


    // MARK: Pantalla

    func cancelar() { cancelarSubida = true }

    func datosResumen() -> DatosResumen {
        DatosResumen(fecha: Date(), tiempo: tiempo, evento: evento, tareas: tareas)
    }

    /// Qué tarjeta toca: música sonando > resumen > evento próximo > tiempo.
    func tarjetaActual() -> (String, String, () -> CGImage?)? {
        if ajustes.tarjetaMusica, let c = cancion {
            return ("musica-\(c.app)-\(c.titulo)-\(c.portada != nil)", "Música: \(c.titulo)", { renderizar(TarjetaMusica(c: c)) })
        }
        if ajustes.tarjetaResumen {
            // Cambia de id (y se resube) cada X minutos, o antes si cambia el evento o las tareas.
            let tramo = Int(Date().timeIntervalSince1970) / (max(5, ajustes.resumenMinutos) * 60)
            let ev = evento.map { "\($0.titulo)\($0.inicio <= Date())" } ?? "-"
            let id = "resumen-\(tramo)-\(ev)-\(tareas.prefix(4).joined(separator: "|"))"
            return (id, "Resumen", { renderizar(TarjetaResumen(d: self.datosResumen())) })
        }
        if ajustes.tarjetaCalendario, let e = evento, e.inicio.timeIntervalSinceNow < 3 * 3600 {
            let fase = e.inicio <= Date() ? "ya" : (e.inicio.timeIntervalSinceNow < 3600 ? "pronto" : "luego")
            return ("evento-\(e.titulo)-\(e.inicio.timeIntervalSince1970)-\(fase)", "Evento: \(e.titulo)", { renderizar(TarjetaEvento(e: e)) })
        }
        if ajustes.tarjetaTiempo, let t = tiempo {
            return ("tiempo-\(t.ciudad)-\(t.temp)-\(t.codigo)", "Tiempo: \(t.ciudad)", { renderizar(TarjetaTiempo(t: t)) })
        }
        return nil
    }

    func refrescarTarjeta() {
        siguientePantalla()
    }

    private var tareaTiempo: Task<Void, Never>?

    /// Pide el tiempo. Espera un momento por si sigues escribiendo la ciudad, y descarta respuestas viejas.
    func actualizarTiempo() {
        guard ajustes.tarjetaTiempo || ajustes.tarjetaResumen else { return }
        tareaTiempo?.cancel()
        tareaTiempo = Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            let ciudad = ajustes.ciudad
            do {
                let t = try await FuenteTiempo.pedir(ciudad: ciudad)
                guard !Task.isCancelled, ciudad == ajustes.ciudad else { return }
                tiempo = t
                registrar("tiempo: \(t.ciudad) \(t.temp)° código \(t.codigo)")
                refrescarTarjeta()
            } catch {
                if !Task.isCancelled { mensaje = error.localizedDescription }
            }
        }
    }

    /// Vuelve a subir la tarjeta ya mismo (con datos frescos).
    func actualizarYa() {
        enPantalla = nil
        actualizarTareas()
        if calendario.permiso { evento = calendario.proximo() }
        siguientePantalla(forzar: true)
    }

    func actualizarTareas() {
        calendario.tareasDeHoy { t in if t != self.tareas { self.tareas = t } }
    }

    /// Decide qué subir a continuación. Una sola subida a la vez.
    func siguientePantalla(forzar: Bool = false) {
        guard conectado, subida == nil else { return }
        guard let t = tarjetaActual(), t.0 != enPantalla else { return }
        // Las tarjetas automáticas, como mucho una vez cada 45 s (cuidan la memoria del teclado).
        let espera = 45 - Date().timeIntervalSince(ultimaSubidaAuto)
        if !forzar && espera > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + espera + 0.5) { self.siguientePantalla() }
            return
        }
        guard let img = t.2() else { return }
        ultimaSubidaAuto = Date()
        let c = Contenido(id: t.0, nombre: t.1, frames: [Teclado.rgb565(img, rellenar: true)], retardo: 0)
        subir(c) { _ in self.siguientePantalla() }
    }

    // MARK: Contador de subidas (cada una reescribe la memoria de imágenes del teclado)

    @Published var subidasTotal = UserDefaults.standard.integer(forKey: "subidasTotal")
    @Published var subidasHoy = Calendar.current.isDateInToday(UserDefaults.standard.object(forKey: "subidasDia") as? Date ?? .distantPast)
        ? UserDefaults.standard.integer(forKey: "subidasHoy") : 0

    private func contarSubida() {
        let d = UserDefaults.standard
        if !Calendar.current.isDateInToday(d.object(forKey: "subidasDia") as? Date ?? .distantPast) { subidasHoy = 0 }
        subidasHoy += 1; subidasTotal += 1
        d.set(subidasHoy, forKey: "subidasHoy"); d.set(Date(), forKey: "subidasDia"); d.set(subidasTotal, forKey: "subidasTotal")
    }

    private func subir(_ c: Contenido, hecho: @escaping (Bool) -> Void) {
        cancelarSubida = false
        subida = (c.nombre, 0)
        teclado.cola.async { [teclado] in
            var err: Error?
            do {
                try teclado.subirPantalla(frames: c.frames, retardoMs: c.retardo,
                                          cancelado: { DispatchQueue.main.sync { self.cancelarSubida } }) { h, t in
                    let pct = h * 100 / t
                    DispatchQueue.main.async { if self.subida?.pct != pct { self.subida = (c.nombre, pct) } }
                }
            } catch { err = error }
            DispatchQueue.main.async {
                self.subida = nil
                registrar("subida \(c.nombre): \(err?.localizedDescription ?? "OK")")
                if let err {
                    self.mensaje = err.localizedDescription
                    self.enPantalla = nil
                } else {
                    self.enPantalla = c.id
                    self.mensaje = nil
                    self.contarSubida()
                }
                self.recalcularLuces()
                hecho(err == nil)
            }
        }
    }

    // MARK: Inicio de sesión

    var abreAlIniciar: Bool { SMAppService.mainApp.status == .enabled }
    func alternarInicioSesion() {
        do {
            if abreAlIniciar { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
            objectWillChange.send()
        } catch { mensaje = "Inicio de sesión: \(error.localizedDescription)" }
    }
}

// MARK: - Volumen del Mac

func volumenMac() -> Int? {
    var dev = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                          mScope: kAudioObjectPropertyScopeGlobal,
                                          mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr,
          dev != 0 else { return nil }
    var mute = UInt32(0)
    size = UInt32(MemoryLayout<UInt32>.size)
    addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                      mScope: kAudioDevicePropertyScopeOutput,
                                      mElement: kAudioObjectPropertyElementMain)
    if AudioObjectHasProperty(dev, &addr),
       AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &mute) == noErr, mute != 0 { return 0 }
    var vol = Float32(0)
    size = UInt32(MemoryLayout<Float32>.size)
    addr.mSelector = kAudioHardwareServiceDeviceProperty_VirtualMainVolume
    guard AudioObjectHasProperty(dev, &addr),
          AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &vol) == noErr else { return nil }
    return max(0, min(100, Int((vol * 100).rounded())))
}
