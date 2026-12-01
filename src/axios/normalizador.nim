## Normalizador (fase 1 del pipeline).
##
## Recibe el texto tal como llega del teclado de un funcionario y devuelve:
##   - texto en minúsculas, con espacios simples y signos separados,
##   - los números escritos con letras convertidos a valor,
##   - la lista de cambios, para poder mostrarlos en la traza.
##
## Decisión D-006: NO se borran las tildes. «qué» y «que», «él» y «el»,
## «sí» y «si» cambian la función gramatical. Se normaliza la forma
## tipográfica, no la información.

import std/[strutils, tables, unicode]

type
  Cambio* = object
    antes*: string
    despues*: string
    motivo*: string

  NumeroEscrito* = object
    texto*: string          ## cómo estaba escrito («dos mil quince»)
    valor*: int

  Normalizado* = object
    texto*: string
    cambios*: seq[Cambio]
    numeros*: seq[NumeroEscrito]

# --- Limpieza tipográfica ----------------------------------------------------

proc minuscula(r: Rune): Rune =
  ## toLower de Nim no cubre las mayúsculas acentuadas del español.
  case r.int
  of 0xC1: Rune(0xE1)   # Á -> á
  of 0xC9: Rune(0xE9)   # É -> é
  of 0xCD: Rune(0xED)   # Í -> í
  of 0xD3: Rune(0xF3)   # Ó -> ó
  of 0xDA: Rune(0xFA)   # Ú -> ú
  of 0xDC: Rune(0xFC)   # Ü -> ü
  of 0xD1: Rune(0xF1)   # Ñ -> ñ
  else:
    if r.int >= ord('A') and r.int <= ord('Z'):
      Rune(r.int + 32)
    else:
      r

proc limpiar(crudo: string): string =
  for r in crudo.toRunes:
    let c = minuscula(r)
    case c.int
    of 0x09, 0x0A, 0x0D, 0xA0: result.add ' '   # tabulador, saltos, NBSP
    of 0x201C, 0x201D, 0x00AB, 0x00BB: result.add '"'
    of 0x2013, 0x2014: result.add '-'
    of 0x2026: result.add "..."
    else: result.add $c

proc esDigito(r: Rune): bool =
  r.int >= 0x30 and r.int <= 0x39

proc esLetra(r: Rune): bool =
  r.int >= 0x80 or (r.int >= ord('a') and r.int <= ord('z'))

proc unirMiles(s: string): string =
  ## «2.015» y «2,015» son el número 2015, no tres tokens.
  let rs = s.toRunes
  for k in 0 ..< rs.len:
    let r = rs[k]
    if (r.int == ord('.') or r.int == ord(',')) and k > 0 and k + 3 < rs.len and
       esDigito(rs[k-1]) and esDigito(rs[k+1]) and esDigito(rs[k+2]) and
       esDigito(rs[k+3]) and (k + 4 >= rs.len or not esDigito(rs[k+4])):
      discard
    else:
      result.add $r

# --- Tokenizado mínimo para poder leer números en letras ---------------------

proc partir(texto: string): seq[string] =
  ## Corta en palabras, números y signos sueltos. No clasifica: sólo separa.
  var actual = ""
  var tipo = 0   # 1 = letras, 2 = dígitos, 0 = nada
  for r in texto.toRunes:
    if esDigito(r) or esLetra(r):
      let t = if esDigito(r): 2 else: 1
      if tipo != 0 and tipo != t:
        result.add actual
        actual = ""
      tipo = t
      actual.add $r
    elif r.int == ord(' '):
      if actual.len > 0:
        result.add actual
        actual = ""
      tipo = 0
    else:
      if actual.len > 0:
        result.add actual
        actual = ""
      tipo = 0
      result.add $r
  if actual.len > 0: result.add actual

proc consumirNumero(tokens: seq[string], i: var int,
                    numerales: Table[string, int]): int =
  ## Suma un tramo de numerales escritos con letras.
  ## «dos mil quince» = 2*1000 + 15, no 2+1000+15.
  var total = 0
  var actual = 0
  var ultimoFueNumero = false
  while i < tokens.len:
    let t = tokens[i]
    if numerales.hasKey(t):
      let v = numerales[t]
      if v == 1000:
        if actual == 0: actual = 1
        total += actual * 1000
        actual = 0
      else:
        actual += v
      ultimoFueNumero = true
      inc i
    elif t == "y" and ultimoFueNumero and i + 1 < tokens.len and
         numerales.hasKey(tokens[i+1]):
      inc i
    else:
      break
  total + actual

# --- Fase -------------------------------------------------------------------

proc normalizar*(crudo: string, numerales: Table[string, int]): Normalizado =
  let tokens = partir(unirMiles(limpiar(crudo)))
  var salida: seq[string]
  var i = 0
  while i < tokens.len:
    let t = tokens[i]
    if numerales.hasKey(t):
      let desde = i
      let valor = consumirNumero(tokens, i, numerales)
      let escrito = tokens[desde ..< i].join(" ")
      salida.add $valor
      result.numeros.add NumeroEscrito(texto: escrito, valor: valor)
      if escrito != $valor:
        result.cambios.add Cambio(antes: escrito, despues: $valor,
                                  motivo: "número escrito con letras")
    elif t.len > 0 and t[0].isDigit:
      # dígitos con separador de miles ya unidos por unirMiles
      salida.add t
      inc i
    else:
      salida.add t
      inc i
  result.texto = salida.join(" ").strip
