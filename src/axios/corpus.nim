## Lectura de los archivos de corpus (manuales y archivos de señales).
##
## Los dos formatos que entrega Axios son de texto plano, un registro por
## línea y campos separados por «|». Las líneas que empiezan con «#» son
## comentarios.

import std/[strutils, os]


type
  ErrorCorpus* = object of CatchableError

  Linea* = object
    numero*: int
    campos*: seq[string]

proc leerCorpus*(ruta: string): seq[Linea] =
  if not fileExists(ruta):
    raise newException(ErrorCorpus, "no existe el archivo: " & ruta)
  var n = 0
  for crudo in lines(ruta):
    inc n
    let limpia = crudo.strip
    if limpia.len == 0 or limpia.startsWith("#"): continue
    var campos: seq[string]
    for campo in limpia.split('|'):
      campos.add campo.strip
    result.add Linea(numero: n, campos: campos)

proc campo*(l: Linea, i: int, obligatorio = false): string =
  if i < l.campos.len: return l.campos[i]
  if obligatorio:
    raise newException(ErrorCorpus,
      "línea " & $l.numero & ": falta el campo " & $i)
  ""

proc tipo*(l: Linea): string =
  l.campo(0)
