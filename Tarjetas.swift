// Diseños de 320x172 para la pantalla del teclado, hechos en SwiftUI y renderizados a imagen.
import SwiftUI
import AppKit

let TAM_PANTALLA = CGSize(width: 320, height: 172)

@MainActor
func renderizar<V: View>(_ v: V) -> CGImage? {
    let r = ImageRenderer(content: v.frame(width: TAM_PANTALLA.width, height: TAM_PANTALLA.height).clipped())
    r.scale = 1
    return r.cgImage
}

// MARK: - Piezas comunes

/// Pasa un NSImage (p. ej. un icono de app) a mapa de bits; ImageRenderer no dibuja bien los iconos "perezosos".
func bitmap(_ img: NSImage, lado: Int = 128) -> CGImage? {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: lado, pixelsHigh: lado, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    guard let rep else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    img.draw(in: NSRect(x: 0, y: 0, width: lado, height: lado))
    NSGraphicsContext.restoreGraphicsState()
    return rep.cgImage
}

struct Fondo: View {
    var a: Color, b: Color
    var body: some View {
        ZStack {
            LinearGradient(colors: [a, b], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [.white.opacity(0.18), .clear], center: .topLeading, startRadius: 0, endRadius: 220)
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

func horaCorta(_ d: Date) -> String {
    let f = DateFormatter(); f.dateFormat = "HH:mm"; return f.string(from: d)
}

// MARK: - Música

struct TarjetaMusica: View {
    var c: Cancion
    var body: some View {
        ZStack {
            if let p = c.portada.flatMap({ bitmap($0, lado: 300) }) {
                Image(decorative: p, scale: 1).resizable().scaledToFill().blur(radius: 22).opacity(0.75)
                Color.black.opacity(0.35)
            } else {
                Fondo(a: Color(hex: c.app == "Spotify" ? 0x1DB954 : 0xFA2D48), b: Color(hex: 0x111111))
            }
            HStack(spacing: 14) {
                Group {
                    if let p = c.portada.flatMap({ bitmap($0, lado: 300) }) {
                        Image(decorative: p, scale: 1).resizable().scaledToFill()
                    } else {
                        ZStack { Color.white.opacity(0.12); Image(systemName: "music.note").font(.system(size: 50)) }
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 132, height: 132)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .shadow(radius: 8)
                VStack(alignment: .leading, spacing: 4) {
                    Label(c.app == "Spotify" ? "Spotify" : "Música", systemImage: "waveform")
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white.opacity(0.7))
                    Text(c.titulo).font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(.white).lineLimit(3)
                    Text(c.artista).font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.8)).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
        }
    }
}

// MARK: - Tiempo

struct TarjetaTiempo: View {
    var t: Tiempo
    var fecha = Date()
    var body: some View {
        let colores: (UInt32, UInt32) = !t.esDeDia ? (0x1E2A5A, 0x070B1F)
            : (t.codigo <= 2 ? (0x3BA7FF, 0x1460C9) : (0x7E8CA8, 0x3B4560))
        ZStack {
            Fondo(a: Color(hex: colores.0), b: Color(hex: colores.1))
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.ciudad.uppercased()).font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75)).kerning(1).lineLimit(1)
                    Text("\(t.temp)°").font(.system(size: 64, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(t.descripcion).font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.9))
                    Text("↑\(t.max)°  ↓\(t.min)°").font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                }
                Spacer(minLength: 0)
                Image(systemName: t.simbolo).symbolRenderingMode(.multicolor)
                    .font(.system(size: 78)).shadow(color: .black.opacity(0.25), radius: 6)
            }
            .padding(.horizontal, 22)
        }
    }
}

// MARK: - Calendario

struct TarjetaEvento: View {
    var e: Evento
    var body: some View {
        let ahora = Date()
        let enCurso = e.inicio <= ahora
        let mins = Int(e.inicio.timeIntervalSince(ahora) / 60)
        let cuando = enCurso ? "AHORA" : (mins < 60 ? "EN \(max(1, mins)) MIN" : "A LAS \(horaCorta(e.inicio))")
        ZStack(alignment: .leading) {
            Fondo(a: Color(hex: 0x24222E), b: Color(hex: 0x111016))
            HStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 3).fill(Color(nsColor: e.color)).frame(width: 7)
                VStack(alignment: .leading, spacing: 5) {
                    Label(cuando, systemImage: "calendar")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color(nsColor: e.color))
                    Text(e.titulo).font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(.white).lineLimit(2)
                    Text("\(horaCorta(e.inicio)) – \(horaCorta(e.fin))")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                    if let l = e.lugar, !l.isEmpty {
                        Label(l, systemImage: "mappin.and.ellipse").lineLimit(1)
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 20).padding(.horizontal, 18)
        }
    }
}


// MARK: - Resumen (tu día + previsión del tiempo)

struct DatosResumen {
    var fecha = Date()
    var tiempo: Tiempo?
    var evento: Evento?
    var tareas: [String] = []
}

struct TarjetaResumen: View {
    var d: DatosResumen

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            cabecera
            Rectangle().fill(.white.opacity(0.1)).frame(height: 1)
            if let e = d.evento { evento(e) }
            tareas
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
        .frame(width: TAM_PANTALLA.width, height: TAM_PANTALLA.height, alignment: .topLeading)
        .background(LinearGradient(colors: [Color(hex: 0x1A1D2E), Color(hex: 0x0B0C14)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .environment(\.colorScheme, .dark)
    }

    // Fecha grande a la izquierda, tiempo actual grande a la derecha
    var cabecera: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: -3) {
                Text(fecha("EEEE").uppercased()).font(.system(size: 12, weight: .heavy, design: .rounded))
                    .kerning(1.2).foregroundStyle(Color(hex: 0xFF6B6B))
                Text(fecha("d MMM")).font(.system(size: 32, weight: .bold, design: .rounded)).foregroundStyle(.white)
            }
            Spacer(minLength: 0)
            if let t = d.tiempo {
                HStack(spacing: 6) {
                    Image(systemName: t.simbolo).symbolRenderingMode(.multicolor).font(.system(size: 34))
                    VStack(alignment: .leading, spacing: -3) {
                        Text("\(t.temp)°").font(.system(size: 32, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        Text("↑\(t.max)° ↓\(t.min)°").font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
            }
        }
    }

    func evento(_ e: Evento) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(Color(nsColor: e.color)).frame(width: 5)
            VStack(alignment: .leading, spacing: 0) {
                Text(e.inicio <= d.fecha ? "AHORA" : "A LAS \(horaCorta(e.inicio))")
                    .font(.system(size: 11, weight: .heavy, design: .rounded)).foregroundStyle(Color(nsColor: e.color))
                Text(e.titulo).font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(.white).lineLimit(1)
            }
        }
        .frame(height: 38)
    }

    @ViewBuilder var tareas: some View {
        let max = d.evento == nil ? 3 : 2
        VStack(alignment: .leading, spacing: 4) {
            if d.tareas.isEmpty {
                Label("Nada pendiente hoy", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Color(hex: 0x34C759))
            } else {
                ForEach(Array(d.tareas.prefix(max).enumerated()), id: \.offset) { i, t in
                    HStack(spacing: 7) {
                        Image(systemName: "circle").font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.5))
                        Text(t).lineLimit(1).foregroundStyle(.white.opacity(0.92))
                        Spacer(minLength: 0)
                        if i == max - 1 && d.tareas.count > max {
                            Text("+\(d.tareas.count - max)").font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.45))
                        }
                    }
                }
            }
        }
        .font(.system(size: 16, weight: .semibold, design: .rounded))
    }

    func fecha(_ formato: String) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "es_ES"); f.dateFormat = formato
        return f.string(from: d.fecha)
    }
}
