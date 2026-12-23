// Fuentes de datos: tiempo, calendario, música, modo concentración, CPU y batería.
import AppKit
import EventKit
import IOKit.ps

// MARK: - Tiempo (Open-Meteo, sin clave)

struct HoraTiempo: Equatable {
    var hora: Date
    var temp: Int
    var codigo: Int
    var lluvia: Int          // probabilidad de precipitación, %
    var esDeDia: Bool
    var simbolo: String { Tiempo.simbolo(codigo, esDeDia) }
}

struct Tiempo: Equatable {
    var ciudad: String
    var temp: Int
    var max: Int
    var min: Int
    var codigo: Int
    var esDeDia: Bool
    var horas: [HoraTiempo] = []     // previsión por horas desde la hora actual

    var simbolo: String { Tiempo.simbolo(codigo, esDeDia) }

    /// Previsión para dentro de `n` horas (0 = ahora).
    func dentroDe(_ n: Int) -> HoraTiempo? { n < horas.count ? horas[n] : nil }

    static func simbolo(_ codigo: Int, _ esDeDia: Bool) -> String {
        switch codigo {
        case 0: return esDeDia ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return esDeDia ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    var descripcion: String {
        switch codigo {
        case 0: return "Despejado"
        case 1: return "Casi despejado"
        case 2: return "Algunas nubes"
        case 3: return "Nublado"
        case 45, 48: return "Niebla"
        case 51...57: return "Llovizna"
        case 61...67: return "Lluvia"
        case 71...77: return "Nieve"
        case 80...82: return "Chubascos"
        case 85, 86: return "Chubascos de nieve"
        case 95...99: return "Tormenta"
        default: return "—"
        }
    }
}

enum FuenteTiempo {
    static func pedir(ciudad: String) async throws -> Tiempo {
        var g = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        g.queryItems = [.init(name: "name", value: ciudad), .init(name: "count", value: "1"),
                        .init(name: "language", value: "es")]
        let (gd, _) = try await URLSession.shared.data(from: g.url!)
        guard let gj = try JSONSerialization.jsonObject(with: gd) as? [String: Any],
              let r = (gj["results"] as? [[String: Any]])?.first,
              let lat = r["latitude"] as? Double, let lon = r["longitude"] as? Double
        else { throw ErrorTeclado.fallo("No encuentro la ciudad \(ciudad).") }
        let nombre = r["name"] as? String ?? ciudad

        var f = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        f.queryItems = [.init(name: "latitude", value: "\(lat)"), .init(name: "longitude", value: "\(lon)"),
                        .init(name: "current", value: "temperature_2m,weather_code,is_day"),
                        .init(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
                        .init(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability,is_day"),
                        .init(name: "timezone", value: "auto"), .init(name: "timeformat", value: "unixtime"),
                        .init(name: "forecast_days", value: "2")]
        let (fd, _) = try await URLSession.shared.data(from: f.url!)
        guard let fj = try JSONSerialization.jsonObject(with: fd) as? [String: Any],
              let c = fj["current"] as? [String: Any], let d = fj["daily"] as? [String: Any]
        else { throw ErrorTeclado.fallo("Respuesta del tiempo inesperada.") }
        let num: (Any?) -> Int = { Int((($0 as? Double) ?? 0).rounded()) }
        var horas: [HoraTiempo] = []
        if let h = fj["hourly"] as? [String: Any], let ts = h["time"] as? [Double] {
            let temps = h["temperature_2m"] as? [Double] ?? []
            let cods = h["weather_code"] as? [Int] ?? []
            let lluv = h["precipitation_probability"] as? [Int] ?? []
            let dias = h["is_day"] as? [Int] ?? []
            let ahora = Date().timeIntervalSince1970 - 3600
            for (i, t) in ts.enumerated() where t >= ahora && i < temps.count && i < cods.count {
                horas.append(HoraTiempo(hora: Date(timeIntervalSince1970: t), temp: Int(temps[i].rounded()),
                                        codigo: cods[i], lluvia: i < lluv.count ? lluv[i] : 0,
                                        esDeDia: i < dias.count ? dias[i] == 1 : true))
            }
        }
        return Tiempo(ciudad: nombre,
                      temp: num(c["temperature_2m"]),
                      max: num((d["temperature_2m_max"] as? [Double])?.first),
                      min: num((d["temperature_2m_min"] as? [Double])?.first),
                      codigo: (c["weather_code"] as? Int) ?? 3,
                      esDeDia: ((c["is_day"] as? Int) ?? 1) == 1,
                      horas: horas)
    }
}

// MARK: - Calendario

struct Evento: Equatable {
    var titulo: String
    var inicio: Date
    var fin: Date
    var todoElDia: Bool
    var color: NSColor
    var lugar: String?
}

final class FuenteCalendario {
    let store = EKEventStore()
    private(set) var permiso = FuenteCalendario.autorizado(.event)

    func pedirPermiso(_ hecho: @escaping (Bool) -> Void) {
        pedirAcceso(.event) { ok in self.permiso = ok; hecho(ok) }
    }

    private(set) var permisoRecordatorios = FuenteCalendario.autorizado(.reminder)

    func pedirPermisoRecordatorios(_ hecho: @escaping (Bool) -> Void) {
        pedirAcceso(.reminder) { ok in self.permisoRecordatorios = ok; hecho(ok) }
    }

    /// macOS 14 separó el acceso total del de solo escritura; macOS 13 solo tiene un permiso.
    private static func autorizado(_ tipo: EKEntityType) -> Bool {
        let estado = EKEventStore.authorizationStatus(for: tipo)
        if #available(macOS 14.0, *) { return estado == .fullAccess }
        return estado == .authorized
    }

    private func pedirAcceso(_ tipo: EKEntityType, _ hecho: @escaping (Bool) -> Void) {
        let respuesta: (Bool, Error?) -> Void = { ok, _ in DispatchQueue.main.async { hecho(ok) } }
        guard #available(macOS 14.0, *) else { return store.requestAccess(to: tipo, completion: respuesta) }
        if tipo == .event { store.requestFullAccessToEvents(completion: respuesta) }
        else { store.requestFullAccessToReminders(completion: respuesta) }
    }

    /// Recordatorios pendientes para hoy (o atrasados), ordenados por fecha.
    func tareasDeHoy(_ hecho: @escaping ([String]) -> Void) {
        guard permisoRecordatorios else { hecho([]); return }
        let fin = Calendar.current.startOfDay(for: Date()).addingTimeInterval(24 * 3600)
        let p = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: fin, calendars: nil)
        store.fetchReminders(matching: p) { rs in
            let titulos = (rs ?? [])
                .sorted { ($0.dueDateComponents?.date ?? .distantPast) < ($1.dueDateComponents?.date ?? .distantPast) }
                .compactMap { $0.title }.filter { !$0.isEmpty }
            DispatchQueue.main.async { hecho(titulos) }
        }
    }

    /// Siguiente evento (o el que está en curso) en las próximas 12 horas.
    func proximo() -> Evento? {
        guard permiso else { return nil }
        let ahora = Date()
        let p = store.predicateForEvents(withStart: ahora.addingTimeInterval(-3600),
                                         end: ahora.addingTimeInterval(12 * 3600), calendars: nil)
        return store.events(matching: p)
            .filter { !$0.isAllDay && $0.endDate > ahora }
            .sorted { $0.startDate < $1.startDate }
            .first
            .map { Evento(titulo: $0.title ?? "Evento", inicio: $0.startDate, fin: $0.endDate,
                          todoElDia: $0.isAllDay, color: $0.calendar.color ?? .systemBlue,
                          lugar: $0.location) }
    }
}

// MARK: - Música (Apple Music y Spotify)

struct Cancion: Equatable {
    var titulo: String
    var artista: String
    var album: String
    var app: String
    var portada: NSImage?
    static func == (a: Cancion, b: Cancion) -> Bool {
        a.titulo == b.titulo && a.artista == b.artista && a.app == b.app && (a.portada == nil) == (b.portada == nil)
    }
}

final class FuenteMusica {
    var alCambiar: ((Cancion?) -> Void)?
    private(set) var actual: Cancion?

    func empezar() {
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: .init("com.apple.Music.playerInfo"), object: nil, queue: .main) { [weak self] n in
            self?.recibir(n.userInfo, app: "Music")
        }
        dnc.addObserver(forName: .init("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main) { [weak self] n in
            self?.recibir(n.userInfo, app: "Spotify")
        }
    }

    private func recibir(_ info: [AnyHashable: Any]?, app: String) {
        let estado = info?["Player State"] as? String ?? ""
        guard estado == "Playing" else {
            if actual?.app == app { actual = nil; alCambiar?(nil) }
            return
        }
        let titulo = info?["Name"] as? String ?? ""
        let artista = info?["Artist"] as? String ?? ""
        let album = info?["Album"] as? String ?? ""
        if let a = actual, a.titulo == titulo, a.artista == artista, a.app == app { return }
        let c = Cancion(titulo: titulo, artista: artista, album: album, app: app, portada: nil)
        actual = c
        alCambiar?(c)
        // La portada se pide aparte (AppleScript; la primera vez macOS pide permiso).
        DispatchQueue.global().async { [weak self] in
            let img = FuenteMusica.portada(app: app)
            DispatchQueue.main.async {
                guard let self, let img, self.actual?.titulo == titulo, self.actual?.app == app else { return }
                self.actual?.portada = img
                self.alCambiar?(self.actual)
            }
        }
    }

    private static func portada(app: String) -> NSImage? {
        if app == "Spotify" {
            guard let url = ejecutar("tell application \"Spotify\" to artwork url of current track")?.stringValue,
                  let u = URL(string: url), let d = try? Data(contentsOf: u) else { return nil }
            return NSImage(data: d)
        }
        guard let d = ejecutar("tell application \"Music\" to get raw data of artwork 1 of current track")?.data
        else { return nil }
        return NSImage(data: d)
    }

    private static func ejecutar(_ codigo: String) -> NSAppleEventDescriptor? {
        var err: NSDictionary?
        return NSAppleScript(source: codigo)?.executeAndReturnError(&err)
    }
}

// MARK: - Concentración (Focus / No molestar)

enum FuenteConcentracion {
    /// nil = no se puede leer (falta Acceso total al disco).
    static func activa() -> Bool? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/DoNotDisturb/DB/Assertions.json")
        guard let d = try? Data(contentsOf: url),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        let datos = j["data"] as? [[String: Any]] ?? []
        return datos.contains { !(($0["storeAssertionRecords"] as? [Any]) ?? []).isEmpty }
    }
}

// MARK: - CPU y batería

final class FuenteSistema {
    private var anterior: [UInt32]?

    /// Uso de CPU 0-100 desde la última llamada.
    func cpu() -> Int? {
        var info = host_cpu_load_info()
        var n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &n)
            }
        }
        guard r == KERN_SUCCESS else { return nil }
        let t = [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3] // user, system, idle, nice
        defer { anterior = t }
        guard let a = anterior else { return nil }
        let d = zip(t, a).map { Double($0 &- $1) }
        let total = d.reduce(0, +)
        guard total > 0 else { return nil }
        return Int(((total - d[2]) / total * 100).rounded())
    }

    /// Memoria en uso, 0-100 (activa + fija + comprimida).
    func ram() -> Int? {
        var info = vm_statistics64()
        var n = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &n)
            }
        }
        guard r == KERN_SUCCESS else { return nil }
        let pagina = Double(vm_kernel_page_size)
        let usada = Double(UInt64(info.active_count) + UInt64(info.wire_count) + UInt64(info.compressor_page_count)) * pagina
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        return Int((usada / total * 100).rounded())
    }

    /// (porcentaje usado, GB libres) del disco principal.
    func disco() -> (Int, Int)? {
        let url = URL(fileURLWithPath: "/")
        guard let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let total = v.volumeTotalCapacity, let libre = v.volumeAvailableCapacityForImportantUsage, total > 0
        else { return nil }
        let usado = Int((1 - Double(libre) / Double(total)) * 100)
        return (usado, Int(libre / 1_000_000_000))
    }

    /// (porcentaje, cargando) de la batería interna, o nil si no hay.
    func bateria() -> (Int, Bool)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let lista = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in lista {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let cap = d[kIOPSCurrentCapacityKey] as? Int else { continue }
            let cargando = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            return (cap, cargando)
        }
        return nil
    }
}
