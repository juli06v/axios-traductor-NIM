## Rutas del proyecto: encontrar la raíz y los archivos de datos.

import std/[os, algorithm]

proc raizProyecto*(): string =
  ## Sube desde el directorio actual hasta encontrar axios.nimble.
  var dir = getCurrentDir()
  while true:
    if fileExists(dir / "axios.nimble"): return dir
    let padre = parentDir(dir)
    if padre == dir: break
    dir = padre
  getCurrentDir()

proc dirDatos*(): string =
  raizProyecto() / "datos"

proc rutaBd*(nombre = "axios.db"): string =
  dirDatos() / nombre

proc rutaManual*(version = "0.7"): string =
  dirDatos() / ("manual_" & version & ".txt")

proc archivosSenales*(): seq[string] =
  ## Todos los datos/senales_*.txt en orden alfabético (semana 1, semana 2...).
  let dir = dirDatos()
  if not dirExists(dir): return @[]
  for ruta in walkFiles(dir / "senales_*.txt"):
    result.add ruta
  result.sort()
