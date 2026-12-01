## Analizador léxico del español: autómata finito determinista escrito a mano.
##
## No usa expresiones regulares ni generadores. La tabla `Transicion` es el
## autómata completo: 6 estados x 6 categorías, sin transiciones ausentes.
##
## Las posiciones son índices de carácter (rune) sobre el texto normalizado,
## con `fin` exclusivo: el token ocupa [inicio, fin).

import std/[strutils, unicode, sequtils]

type
  ClaseAtomo* = enum
    atomPalabra
    atomNumero
    atomSigno
    atomPuntuacion
    atomDesconocido

  Atomo* = object
    clase*: ClaseAtomo
    lexema*: string
    inicio*: int
    fin*: int

  Categoria* = enum
    catLetra, catDigito, catEspacio, catSigno, catPuntuacion, catOtro

  Estado = enum
    q0, qPalabra, qNumero, qSigno, qPuntuacion, qOtro

const Transicion: array[Estado, array[Categoria, Estado]] = [
  # letra      dígito    espacio  signo    puntuación  otro
  [qPalabra,   qNumero,  q0,      qSigno,  qPuntuacion, qOtro],  # q0
  [qPalabra,   q0,       q0,      q0,      q0,          q0],     # qPalabra
  [q0,         qNumero,  q0,      q0,      q0,          q0],     # qNumero
  [q0,         q0,       q0,      q0,      q0,          q0],     # qSigno
  [q0,         q0,       q0,      q0,      q0,          q0],     # qPuntuacion
  [q0,         q0,       q0,      q0,      q0,          qOtro],  # qOtro
]

proc esDigito(r: Rune): bool =
  r.int >= 0x30 and r.int <= 0x39

proc categoria*(r: Rune): Categoria =
  ## Los signos del español que viven fuera del ASCII (¿ ¡ « » “ ”) se
  ## reconocen antes que la regla general «no ASCII = letra».
  if esDigito(r): catDigito
  elif r.int >= ord('a') and r.int <= ord('z'): catLetra
  elif r.int >= ord('A') and r.int <= ord('Z'): catLetra
  elif r.int == 0xBF or r.int == 0xA1 or r.int == ord('?') or r.int == ord('!'):
    catSigno
  elif r.int >= 0x80: catLetra
  elif r.int == ord(' ') or r.int == 0x09 or r.int == 0x0A: catEspacio
  elif r.int == ord('.') or r.int == ord(',') or r.int == ord(';') or
       r.int == ord(':') or r.int == ord('"') or r.int == ord('-') or
       r.int == ord('(') or r.int == ord(')'): catPuntuacion
  else: catOtro

proc claseDe(estado: Estado): ClaseAtomo =
  case estado
  of qPalabra: atomPalabra
  of qNumero: atomNumero
  of qSigno: atomSigno
  of qPuntuacion: atomPuntuacion
  of qOtro: atomDesconocido
  of q0: atomDesconocido

proc textoDe(rs: seq[Rune], desde, hasta: int): string =
  rs[desde ..< hasta].mapIt($it).join("")

proc analizar*(texto: string): seq[Atomo] =
  ## Corre el AFD sobre el texto y devuelve los átomos con su posición.
  let rs = texto.toRunes
  var i = 0
  while i < rs.len:
    var estado = Transicion[q0][categoria(rs[i])]
    if estado == q0:                      # espacio: no produce token
      inc i
      continue
    let inicio = i
    inc i
    while i < rs.len and Transicion[estado][categoria(rs[i])] == estado:
      inc i
    result.add Atomo(clase: claseDe(estado), lexema: textoDe(rs, inicio, i),
                     inicio: inicio, fin: i)

proc descripcion*(c: ClaseAtomo): string =
  case c
  of atomPalabra: "PALABRA"
  of atomNumero: "NÚMERO"
  of atomSigno: "SIGNO"
  of atomPuntuacion: "PUNTUACIÓN"
  of atomDesconocido: "DESCONOCIDO"
