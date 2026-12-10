// RK S98 Bar: app de la barra de menús para el Royal Kludge S98.
import AppKit
import SwiftUI
import Combine

final class Delegado: NSObject, NSApplicationDelegate {
    var item: NSStatusItem!
    let popover = NSPopover()
    var obs: AnyCancellable?

    func applicationDidFinishLaunching(_ n: Notification) {
        MainActor.assumeIsolated {
            let m = Motor.compartido
            item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.button?.action = #selector(alternar)
            item.button?.target = self
            item.button?.imagePosition = .imageLeading

            popover.behavior = .transient
            let host = NSHostingController(rootView: Panel())
            host.sizingOptions = [.preferredContentSize]
            popover.contentViewController = host
            popover.contentSize = NSSize(width: 400, height: 600)

            m.arrancar()
            obs = m.objectWillChange.sink { [weak self] _ in DispatchQueue.main.async { self?.pintar() } }
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.pintar() }
            pintar()

            // Al arrancar solo aparece el icono de la barra de arriba.
            // `open RK\ S98\ Bar.app --args --ventana` abre además la ventana.
            if CommandLine.arguments.contains("--ventana") { abrirVentana() }
            // Pide Accesibilidad para que la app aparezca en Ajustes del Sistema.
            if !VigilanteNotificaciones.tienePermiso(preguntar: false) {
                _ = VigilanteNotificaciones.tienePermiso(preguntar: true)
            }
        }
    }

    /// Si vuelves a abrir la app (doble clic o desde el Dock/Launchpad), se abre la ventana.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        abrirVentana()
        return false
    }

    func abrirVentana() {
        MainActor.assumeIsolated {
            if ventana == nil {
                let h = NSHostingController(rootView: Panel())
                h.sizingOptions = [.preferredContentSize]
                let w = NSWindow(contentViewController: h)
                w.setContentSize(NSSize(width: 400, height: 600))
                w.title = "RK S98 Bar"
                w.styleMask.remove(.resizable)
                w.styleMask.insert(.miniaturizable)
                w.isReleasedWhenClosed = false
                w.center()
                ventana = w
            }
            NSApp.activate(ignoringOtherApps: true)
            ventana?.makeKeyAndOrderFront(nil)
        }
    }
    var ventana: NSWindow?

    func pintar() {
        MainActor.assumeIsolated {
            let m = Motor.compartido
            let simbolo: String
            var texto = ""
            if let s = m.subida { simbolo = "arrow.up.circle"; texto = " \(s.pct)%" }
            else if let p = m.textoPomodoro { simbolo = "timer"; texto = " \(p)" }
            else { simbolo = m.conectado ? "keyboard" : "keyboard.badge.ellipsis" }
            item.button?.image = NSImage(systemSymbolName: simbolo, accessibilityDescription: "RK S98")
            item.button?.title = texto
            item.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        }
    }

    @objc func alternar() {
        guard let b = item.button else { return }
        if popover.isShown { popover.performClose(nil) }
        else {
            popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

setvbuf(stdout, nil, _IOLBF, 0)
let app = NSApplication.shared
let delegado = Delegado()
app.delegate = delegado
app.setActivationPolicy(.accessory)

// Menú de la app (necesario al aparecer en el Dock: Cmd+Q, Cmd+W, Cmd+H…).
let menu = NSMenu()
let itemApp = NSMenuItem(); menu.addItem(itemApp)
let menuApp = NSMenu()
menuApp.addItem(withTitle: "Acerca de RK S98 Bar", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
menuApp.addItem(.separator())
menuApp.addItem(withTitle: "Ocultar RK S98 Bar", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
menuApp.addItem(.separator())
menuApp.addItem(withTitle: "Salir de RK S98 Bar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
itemApp.submenu = menuApp
let itemVentana = NSMenuItem(); menu.addItem(itemVentana)
let menuVentana = NSMenu(title: "Ventana")
menuVentana.addItem(withTitle: "Cerrar", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
menuVentana.addItem(withTitle: "Minimizar", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
itemVentana.submenu = menuVentana
app.mainMenu = menu
app.windowsMenu = menuVentana
app.run()
