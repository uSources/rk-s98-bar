#!/bin/zsh
# Compila RK S98 Bar.app en esta carpeta.
set -e
cd "$(dirname "$0")"
APP="RK S98 Bar.app"
MACOS_MINIMO="13.0"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -target "$(uname -m)-apple-macos$MACOS_MINIMO" -o "$APP/Contents/MacOS/RKS98Bar" main.swift Motor.swift Panel.swift Tarjetas.swift Fuentes.swift Teclado.swift Notificaciones.swift
cp AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>RK S98 Bar</string>
  <key>CFBundleDisplayName</key><string>RK S98 Bar</string>
  <key>CFBundleIdentifier</key><string>local.rks98bar</string>
  <key>CFBundleExecutable</key><string>RKS98Bar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.2</string>
  <key>CFBundleVersion</key><string>3</string>
  <key>LSMinimumSystemVersion</key><string>$MACOS_MINIMO</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSUIElement</key><true/>
  <key>NSCalendarsFullAccessUsageDescription</key><string>Para mostrar tu próximo evento en la pantalla del teclado.</string>
  <key>NSCalendarsUsageDescription</key><string>Para mostrar tu próximo evento en la pantalla del teclado.</string>
  <key>NSRemindersUsageDescription</key><string>Para mostrar tus tareas de hoy en la pantalla del teclado.</string>
  <key>NSRemindersFullAccessUsageDescription</key><string>Para mostrar tus tareas de hoy en la pantalla del teclado.</string>
  <key>NSAppleEventsUsageDescription</key><string>Para leer la portada de la canción que suena en Música o Spotify.</string>
</dict>
</plist>
EOF
codesign --force --sign - -r="designated => identifier \"local.rks98bar\"" "$APP"
echo "Listo: $APP"

# Instala en /Applications y la vuelve a abrir
pkill -x RKS98Bar 2>/dev/null || true   # si no estaba abierta, sigue
sleep 1
rm -rf "/Applications/$APP" && cp -R "$APP" /Applications/
open "/Applications/$APP"
echo "Instalada en /Applications"
