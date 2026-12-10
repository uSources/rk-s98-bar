// Detecta los avisos (banners) de notificación de macOS leyendo la interfaz del
// Centro de Notificaciones con la API de Accesibilidad. Necesita el permiso de
// Accesibilidad en Ajustes del Sistema > Privacidad y seguridad.
import AppKit
import ApplicationServices

struct Aviso {
    var app: String          // nombre de la app (si se reconoce)
    var titulo: String
    var cuerpo: String
    var texto: String        // todo junto, para las reglas
    var icono: NSImage?
}

final class VigilanteNotificaciones {
    /// Se llama en el hilo principal con cada aviso nuevo.
    var alLlegar: ((Aviso) -> Void)?
    private var timer: Timer?
    private var vistos: Set<String> = []
    private let cola = DispatchQueue(label: "rk.ax")

    static func tienePermiso(preguntar: Bool) -> Bool {
        let op = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: preguntar] as CFDictionary
        return AXIsProcessTrustedWithOptions(op)
    }

    var activo: Bool { timer != nil }

    func empezar() {
        parar()
        cola.async { self.vistos = Set(self.avisosVisibles().map { $0.joined(separator: " · ") }) }
        timer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] _ in self?.revisar() }
    }

    func parar() { timer?.invalidate(); timer = nil }

    private func revisar() {
        cola.async { [weak self] in
            guard let self else { return }
            let actuales = self.avisosVisibles()
            let claves = actuales.map { $0.joined(separator: " · ") }
            let nuevos = zip(claves, actuales).filter { !self.vistos.contains($0.0) }
            self.vistos = Set(claves)
            // Si aparecen muchos de golpe es que se ha abierto el Centro de Notificaciones.
            guard !nuevos.isEmpty, nuevos.count <= 2, let partes = nuevos.first?.1 else { return }
            DispatchQueue.main.async { self.alLlegar?(VigilanteNotificaciones.interpretar(partes)) }
        }
    }

    /// Convierte los textos sueltos de un banner en app / título / cuerpo.
    static func interpretar(_ partes: [String]) -> Aviso {
        let texto = partes.joined(separator: " · ")
        let bajo = texto.lowercased()
        // Busca qué app en ejecución aparece en el texto (la de nombre más largo gana).
        let app = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { a -> (String, NSImage?)? in
                guard let n = a.localizedName, n.count >= 3, bajo.contains(n.lowercased()) else { return nil }
                return (n, a.icon)
            }
            .max { $0.0.count < $1.0.count }
        var resto = partes
        if let app {
            resto = resto.filter { $0.caseInsensitiveCompare(app.0) != .orderedSame }
        }
        // La descripción del banner suele repetir todo separado por comas: quédate con lo más útil.
        if resto.count > 1, let d = resto.first, resto.dropFirst().allSatisfy({ d.contains($0) }) {
            resto.removeFirst()
        }
        let titulo = resto.first ?? app?.0 ?? "Notificación"
        let cuerpo = resto.dropFirst().joined(separator: " ")
        return Aviso(app: app?.0 ?? "", titulo: titulo, cuerpo: cuerpo, texto: texto, icono: app?.1)
    }

    /// Textos de cada aviso visible (una lista por aviso).
    private func avisosVisibles() -> [[String]] {
        guard let app = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.notificationcenterui").first else { return [] }
        let raiz = AXUIElementCreateApplication(app.processIdentifier)
        var avisos: [[String]] = []
        for ventana in hijos(raiz, kAXWindowsAttribute) {
            buscar(ventana, profundidad: 0, &avisos)
        }
        return avisos
    }

    private func buscar(_ e: AXUIElement, profundidad: Int, _ avisos: inout [[String]]) {
        guard profundidad < 12 else { return }
        let subrol = (atributo(e, kAXSubroleAttribute) as? String) ?? ""
        if subrol.hasPrefix("AXNotificationCenter") && subrol != "AXNotificationCenterBannerStack" {
            var textos: [String] = []
            if let d = atributo(e, kAXDescriptionAttribute) as? String, !d.isEmpty { textos.append(d) }
            recogerTextos(e, profundidad: 0, &textos)
            if !textos.isEmpty { avisos.append(textos) }
            return
        }
        for h in hijos(e, kAXChildrenAttribute) { buscar(h, profundidad: profundidad + 1, &avisos) }
    }

    private func recogerTextos(_ e: AXUIElement, profundidad: Int, _ textos: inout [String]) {
        guard profundidad < 8 else { return }
        for h in hijos(e, kAXChildrenAttribute) {
            if (atributo(h, kAXRoleAttribute) as? String) == kAXStaticTextRole,
               let v = atributo(h, kAXValueAttribute) as? String, !v.isEmpty { textos.append(v) }
            recogerTextos(h, profundidad: profundidad + 1, &textos)
        }
    }

    private func atributo(_ e: AXUIElement, _ nombre: String) -> AnyObject? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(e, nombre as CFString, &v) == .success ? v : nil
    }

    private func hijos(_ e: AXUIElement, _ nombre: String) -> [AXUIElement] {
        (atributo(e, nombre) as? [AXUIElement]) ?? []
    }
}
