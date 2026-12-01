## Corrector ortográfico (fase 3): distancia de Levenshtein propia.
##
## Sólo se toca una palabra que NO está en el vocabulario, y sólo si hay un
## único candidato a la distancia mínima. Nunca se corrige una palabra válida.

import std/[sets, unicode]
import lexico

type
  Correccion* = object
    posicion*: int
    original*: string
    sugerida*: string
    distancia*: int
    motivo*: string

proc runas(s: string): seq[Rune] = s.toRunes

proc distancia*(a, b: string): int =
  ## Levenshtein sobre caracteres (no bytes): «paz» y «pàz» distan 1.
  let x = a.runas
  let y = b.runas
  if x.len == 0: return y.len
  if y.len == 0: return x.len
  var prev = newSeq[int](y.len + 1)
  var cur = newSeq[int](y.len + 1)
  for j in 0 .. y.len: prev[j] = j
  for i in 1 .. x.len:
    cur[0] = i
    for j in 1 .. y.len:
      let costo = if x[i-1] == y[j-1]: 0 else: 1
      var mejor = prev[j] + 1
      if cur[j-1] + 1 < mejor: mejor = cur[j-1] + 1
      if prev[j-1] + costo < mejor: mejor = prev[j-1] + costo
      cur[j] = mejor
    swap(prev, cur)
  prev[y.len]

proc topePara(palabra: string): int =
  ## Palabras cortas: una sola edición. Largas: hasta dos.
  let n = palabra.runas.len
  if n < 3: 0
  elif n <= 8: 1
  else: 2

proc corregir*(atomos: seq[Atomo], vocabulario: HashSet[string]): seq[Correccion] =
  for atomo in atomos:
    if atomo.clase != atomPalabra: continue
    if atomo.lexema in vocabulario: continue
    let tope = topePara(atomo.lexema)
    if tope == 0: continue

    var mejor = ""
    var mejorDistancia = tope + 1
    var empatados = 0
    for candidato in vocabulario:
      let d = distancia(atomo.lexema, candidato)
      if d < mejorDistancia:
        mejorDistancia = d
        mejor = candidato
        empatados = 1
      elif d == mejorDistancia:
        inc empatados

    if mejor.len > 0 and mejorDistancia <= tope:
      if empatados > 1:
        result.add Correccion(posicion: atomo.inicio, original: atomo.lexema,
                              sugerida: "", distancia: mejorDistancia,
                              motivo: "varios candidatos: no se corrige")
      else:
        result.add Correccion(posicion: atomo.inicio, original: atomo.lexema,
                              sugerida: mejor, distancia: mejorDistancia,
                              motivo: "distancia " & $mejorDistancia)

proc aplicar*(atomos: seq[Atomo], correcciones: seq[Correccion]): seq[Atomo] =
  ## Devuelve los átomos con las correcciones que tienen sugerencia.
  result = atomos
  for c in correcciones:
    if c.sugerida.len == 0: continue
    for i in 0 ..< result.len:
      if result[i].inicio == c.posicion:
        result[i].lexema = c.sugerida
        break
