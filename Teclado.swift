// Protocolo del RK S98 por cable (258a:022b, firmware 7002).
// Basado en la ingeniería inversa de RkS98-Studio (MIT): feature report 9, 520 bytes,
// cabecera de 8 bytes + hasta 512 de datos.
import Foundation
import IOKit.hid
import CoreGraphics
import ImageIO

enum ErrorTeclado: LocalizedError {
    case noConectado, fallo(String)
    var errorDescription: String? {
        switch self {
        case .noConectado: return "El RK S98 no está conectado por cable."
        case .fallo(let s): return s
        }
    }
}

let EFECTOS: [(Int, String)] = [
    (0, "Apagado"), (1, "Fijo"), (2, "Respiración"), (3, "Arcoíris"), (4, "Destello"),
    (5, "Gotas de lluvia"), (6, "Rueda arcoíris"), (7, "Ondas"), (8, "Estrellas"),
    (9, "Estela"), (10, "Serpiente"), (11, "Neón"), (12, "Reactivo"), (13, "Onda seno"),
    (14, "Barrido lateral"), (15, "Molino"), (16, "Cascada"), (17, "Florecer"),
]
/// Índices de la paleta interna del teclado.
let COLORES: [(Int, String)] = [
    (0, "Rojo"), (1, "Verde"), (2, "Azul"), (3, "Amarillo"),
    (4, "Rosa"), (5, "Cian"), (6, "Blanco"), (7, "Multicolor"),
]
/// Arcoíris, Molino y Cascada usan sus propios colores.
let EFECTOS_COLOR_FIJO: Set<Int> = [3, 15, 16]

struct Luces: Equatable {
    var efecto: Int, brillo: Int, velocidad: Int, color: Int
}

final class Teclado: @unchecked Sendable {
    static let VID = 0x258A, PID = 0x022B
    static let ANCHO = 320, ALTO = 172
    static let TAM_FRAME = ANCHO * ALTO * 2          // RGB565
    static let MAX_FRAMES = 100

    /// Todas las operaciones USB pasan por esta cola, una detrás de otra.
    let cola = DispatchQueue(label: "rk.hid")

    // MARK: Acceso al dispositivo

    private func conDispositivo<T>(_ cuerpo: (IOHIDDevice) throws -> T) throws -> T {
        let m = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        IOHIDManagerSetDeviceMatching(m, [kIOHIDVendorIDKey: Teclado.VID,
                                          kIOHIDProductIDKey: Teclado.PID] as CFDictionary)
        IOHIDManagerOpen(m, 0)
        defer { IOHIDManagerClose(m, 0) }
        for d in (IOHIDManagerCopyDevices(m) as? Set<IOHIDDevice>) ?? [] {
            // Solo la interfaz de configuración (contiene el feature report 9 de 520 bytes).
            guard (IOHIDDeviceGetProperty(d, kIOHIDMaxFeatureReportSizeKey as CFString) as? Int ?? 0) >= 520
            else { continue }
            guard IOHIDDeviceOpen(d, 0) == kIOReturnSuccess else {
                throw ErrorTeclado.fallo("macOS no deja abrir el teclado.")
            }
            defer { IOHIDDeviceClose(d, 0) }
            return try cuerpo(d)
        }
        throw ErrorTeclado.noConectado
    }

    private func paquete(_ cmd: UInt8, largo: Int, b2: UInt8 = 0, datos: [UInt8] = []) -> [UInt8] {
        var p = [UInt8](repeating: 0, count: 520)
        p[0] = 9; p[1] = cmd; p[2] = b2; p[3] = 0; p[4] = 1; p[5] = 0
        p[6] = UInt8(largo & 0xFF); p[7] = UInt8(largo >> 8)
        for (i, b) in datos.enumerated() { p[8 + i] = b }
        return p
    }

    private func enviar(_ d: IOHIDDevice, _ p: [UInt8]) throws {
        let r = IOHIDDeviceSetReport(d, kIOHIDReportTypeFeature, 9, p, p.count)
        guard r == kIOReturnSuccess else { throw ErrorTeclado.fallo(String(format: "Error USB 0x%X", r)) }
    }

    /// Pide un dato y espera la respuesta. Si el teclado aún estaba con el comando anterior,
    /// contesta con el ack de ese comando: en ese caso se vuelve a preguntar.
    private func pedir(_ d: IOHIDDevice, _ p: [UInt8]) throws -> [UInt8] {
        for _ in 0..<3 {
            try enviar(d, p)
            usleep(50_000)
            var b = [UInt8](repeating: 0, count: 520)
            var n = b.count
            let r = IOHIDDeviceGetReport(d, kIOHIDReportTypeFeature, 9, &b, &n)
            guard r == kIOReturnSuccess else { throw ErrorTeclado.fallo(String(format: "Error USB 0x%X", r)) }
            if n >= 2, b[1] == p[1] { return Array(b[0..<n]) }
            usleep(100_000)
        }
        throw ErrorTeclado.fallo("Respuesta inesperada.")
    }

    // MARK: Información

    func firmware() throws -> String {
        try conDispositivo { d in
            let r = try pedir(d, paquete(0x82, largo: 10, b2: 1))
            guard r.count >= 18, r[1] == 0x82 else { throw ErrorTeclado.fallo("Respuesta inesperada.") }
            return String(format: "%02X%02X", r[16], r[17])
        }
    }

    // MARK: Hora y volumen

    func estadoPantalla(volumen: Int) throws {
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday], from: Date())
        let y = c.year!
        let datos: [UInt8] = [UInt8(max(0, min(100, volumen))), 0, 0,
                              UInt8(y & 0xFF), UInt8(y >> 8),
                              UInt8(c.month!), UInt8(c.day!),
                              UInt8(c.hour!), UInt8(c.minute!), UInt8(c.second!),
                              UInt8(c.weekday! - 1), 0, 0, 0]
        try conDispositivo { d in
            try enviar(d, paquete(0x0B, largo: 14, datos: datos))
            usleep(100_000)      // el teclado ignora lo que le llegue mientras procesa la hora
        }
    }

    // MARK: Luces

    /// Perfil de 128 bytes (solo lectura).
    func leerPerfil() throws -> [UInt8] {
        try conDispositivo { d in try leerPerfil(d) }
    }

    private func leerPerfil(_ d: IOHIDDevice) throws -> [UInt8] {
        let r = try pedir(d, paquete(0x84, largo: 128))
        guard r.count >= 136, r[0] == 9, r[1] == 0x84, r[2] == 0, r[3] == 0, r[6] == 0x80, r[7] == 0
        else { throw ErrorTeclado.fallo("Respuesta de perfil inesperada.") }
        return Array(r[8..<136])
    }

    /// Escribe el perfil entero y comprueba leyéndolo después.
    func escribirPerfil(_ perfil: [UInt8]) throws {
        precondition(perfil.count == 128)
        try conDispositivo { d in
            try enviar(d, paquete(0x04, largo: 128, datos: perfil))
            usleep(150_000)
            guard try leerPerfil(d) == perfil else {
                throw ErrorTeclado.fallo("El teclado no confirmó el cambio de luces.")
            }
        }
    }

    static func luces(de p: [UInt8]) -> Luces {
        let efecto = Int(p[10])
        if efecto == 0 { return Luces(efecto: 0, brillo: 0, velocidad: 0, color: 0) }
        if p[5] == 1 { return Luces(efecto: efecto, brillo: Int(p[6]), velocidad: Int(p[7]), color: Int(p[8] & 15)) }
        let o = 56 + efecto * 2
        return Luces(efecto: efecto, brillo: Int(p[o]), velocidad: Int(p[o + 1] >> 4), color: Int(p[o + 1] & 15))
    }

    static func aplicar(_ l: Luces, a original: [UInt8]) -> [UInt8] {
        var p = original
        p[9] = 0                       // efectos integrados, no iluminación por tecla
        p[10] = UInt8(l.efecto)
        if l.efecto == 0 { return p }
        var color = l.color
        if EFECTOS_COLOR_FIJO.contains(l.efecto) {
            color = Int(p[5] == 0 ? p[57 + l.efecto * 2] & 15 : p[8])
        }
        let brillo = UInt8(max(0, min(20, l.brillo))), vel = UInt8(max(0, min(4, l.velocidad)))
        if p[5] == 0 {
            let o = 56 + l.efecto * 2
            p[o] = brillo; p[o + 1] = vel << 4 | UInt8(color & 15)
        } else {
            p[6] = brillo; p[7] = vel; p[8] = UInt8(color & 15)
        }
        return p
    }

    // MARK: Pantalla

    /// Sube frames RGB565 (320x172). Llama a `progreso(hechos, total)` desde la cola USB.
    func subirPantalla(frames: [[UInt8]], retardoMs: Int, cancelado: () -> Bool = { false },
                       progreso: @escaping (Int, Int) -> Void) throws {
        guard (1...Teclado.MAX_FRAMES).contains(frames.count),
              frames.allSatisfy({ $0.count == Teclado.TAM_FRAME }) else {
            throw ErrorTeclado.fallo("Frames no válidos.")
        }
        try conDispositivo { d in
            let acks = ColaAcks()
            let ctx = Unmanaged.passUnretained(acks).toOpaque()
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
            defer { buffer.deallocate() }
            IOHIDDeviceRegisterInputReportCallback(d, buffer, 64, { ctx, _, _, _, id, rep, len in
                let a = Unmanaged<ColaAcks>.fromOpaque(ctx!).takeUnretainedValue()
                a.llega(id: id, Array(UnsafeBufferPointer(start: rep, count: len)))
            }, ctx)
            IOHIDDeviceScheduleWithRunLoop(d, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
            defer {
                IOHIDDeviceRegisterInputReportCallback(d, buffer, 64, nil, nil)
                IOHIDDeviceUnscheduleFromRunLoop(d, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
            }
            // Vacía acks antiguos.
            CFRunLoopRunInMode(.defaultMode, 0.05, false)
            acks.vaciar()

            func control(_ modo: UInt8) -> [UInt8] {
                let ret = retardoMs >= 25 ? retardoMs - 25 : retardoMs
                var p = paquete(0x0D, largo: 5)
                p[8] = modo << 6; p[9] = UInt8(frames.count)
                p[11] = UInt8(ret & 0xFF); p[12] = UInt8((ret >> 8) & 0xFF)
                return p
            }
            func conAck(_ p: [UInt8]) throws {
                for _ in 0..<4 {
                    try enviar(d, p)
                    switch acks.esperar(segundos: 3) {
                    case .some(true): return
                    case .some(false): continue
                    case .none: throw ErrorTeclado.fallo("El teclado dejó de responder durante la subida.")
                    }
                }
                throw ErrorTeclado.fallo("El teclado rechazó parte de la imagen.")
            }

            let trozos = (Teclado.TAM_FRAME + 511) / 512
            let total = frames.count * trozos
            var hechos = 0
            do {
                try conAck(control(1))
                for (fi, frame) in frames.enumerated() {
                    for ci in 0..<trozos {
                        if cancelado() { throw ErrorTeclado.fallo("Subida cancelada.") }
                        let ini = ci * 512
                        let trozo = Array(frame[ini..<min(ini + 512, frame.count)])
                        var p = [UInt8](repeating: 0, count: 520)
                        let suma = trozo.reduce(0) { ($0 + Int($1)) & 0xFF }
                        p[0] = 9; p[1] = 0x0C; p[2] = 0; p[3] = UInt8(fi); p[4] = UInt8(ci)
                        p[5] = UInt8(suma); p[6] = UInt8(trozo.count & 0xFF); p[7] = UInt8(trozo.count >> 8)
                        for (i, b) in trozo.enumerated() { p[8 + i] = b }
                        try conAck(p)
                        hechos += 1
                        progreso(hechos, total)
                    }
                }
                try enviar(d, control(0))
                _ = acks.esperar(segundos: 0.5)
            } catch {
                try? enviar(d, control(2))       // abortar
                throw error
            }
        }
    }

    /// Convierte una imagen o GIF en frames RGB565 de 320x172.
    static func prepararImagen(url: URL, rellenar: Bool, maxFrames: Int) throws -> (frames: [[UInt8]], retardoMs: Int) {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw ErrorTeclado.fallo("No puedo abrir la imagen.")
        }
        let n = CGImageSourceGetCount(src)
        guard n > 0 else { throw ErrorTeclado.fallo("La imagen está vacía.") }
        let paso = Int((Double(n) / Double(maxFrames)).rounded(.up))
        var frames: [[UInt8]] = []
        var retardos: [Double] = []
        for i in stride(from: 0, to: n, by: max(1, paso)) {
            guard let img = CGImageSourceCreateImageAtIndex(src, i, nil) else { continue }
            frames.append(rgb565(img, rellenar: rellenar))
            if let props = CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [CFString: Any],
               let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any] {
                let t = (gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
                    ?? (gif[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
                retardos.append(t > 0 ? t : 0.1)
            }
        }
        let medio = retardos.isEmpty ? 0.1 : retardos.reduce(0, +) / Double(retardos.count)
        let retardo = frames.count > 1 ? min(0xFFFF, Int(medio * 1000) * max(1, paso)) : 0
        return (frames, retardo)
    }

    static func rgb565(_ img: CGImage, rellenar: Bool) -> [UInt8] {
        let w = ANCHO, h = ALTO
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { buf in
            let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.interpolationQuality = .high
            let iw = CGFloat(img.width), ih = CGFloat(img.height)
            let s = rellenar ? max(CGFloat(w) / iw, CGFloat(h) / ih) : min(CGFloat(w) / iw, CGFloat(h) / ih)
            let dw = iw * s, dh = ih * s
            ctx.draw(img, in: CGRect(x: (CGFloat(w) - dw) / 2, y: (CGFloat(h) - dh) / 2, width: dw, height: dh))
        }
        var out = [UInt8](repeating: 0, count: w * h * 2)
        for i in 0..<(w * h) {
            let r = UInt16(px[i * 4]), g = UInt16(px[i * 4 + 1]), b = UInt16(px[i * 4 + 2])
            let v = (r >> 3) << 11 | (g >> 2) << 5 | (b >> 3)
            out[i * 2] = UInt8(v >> 8); out[i * 2 + 1] = UInt8(v & 0xFF)   // big-endian
        }
        return out
    }
}

/// Recoge los acks (input report 9) que manda el teclado durante la subida.
final class ColaAcks {
    private var pendientes: [Bool] = []
    var ultimoCrudo: [UInt8] = []

    func llega(id: UInt32, _ r: [UInt8]) {
        ultimoCrudo = r
        // Con ID: 09 0a 06 ESTADO ...   Sin ID: 0a 06 ESTADO ...
        if r.count >= 4, r[0] == 9, r[2] == 6 { pendientes.append(r[3] == 1) }
        else if id == 9, r.count >= 3, r[1] == 6 { pendientes.append(r[2] == 1) }
    }
    func vaciar() { pendientes.removeAll() }

    /// true = ok, false = rechazado, nil = sin respuesta.
    func esperar(segundos: Double) -> Bool? {
        let limite = Date().addingTimeInterval(segundos)
        while pendientes.isEmpty && Date() < limite {
            CFRunLoopRunInMode(.defaultMode, 0.01, true)
        }
        return pendientes.isEmpty ? nil : pendientes.removeFirst()
    }
}
