version       = "0.1.0"
author        = "Equipo Axios UAM"
description   = "Traductor español -> kethari/ozh del Expediente AX-7"
license       = "MIT"
srcDir        = "src"
bin           = @["proyecto_axios"]



requires "nim >= 2.0.0"
requires "db_connector >= 0.1.0"

task dll, "Copia sqlite3.dll junto al ejecutable (Windows)":
  if not dirExists("bin"): mkDir("bin")
  if fileExists("vendor/sqlite3.dll"):
    cpFile("vendor/sqlite3.dll", "bin/sqlite3.dll")
    echo "sqlite3.dll copiada a bin/"
  else:
    echo "falta vendor/sqlite3.dll"

task datos, "Recrea la base y carga el corpus":
  exec "nim c -r --hints:off src/proyecto_axios.nim inicializar"
