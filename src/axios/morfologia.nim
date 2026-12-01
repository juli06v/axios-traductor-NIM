## Análisis morfológico del verbo español (fase 4).
##
## Devuelve infinitivo, raíz, persona, número y tiempo. El futuro perifrástico
## («van a llegar») y el sintético («llegarán») producen el MISMO tiempo: la
## diferencia de forma no pasa al árbol intermedio.

import std/[options, strutils]
import db_connector/db_sqlite
import espanol, lexico

type
  Tiempo* = enum
    tPresente = "presente"
    tPasado = "pasado"
    tFuturo = "futuro"

  Verbo* = object
    infinitivo*: string
    raiz*: string
    forma*: string
    persona*: int          ## 1, 2 o 3
    numero*: string        ## "sg" o "pl"
    tiempo*: Tiempo
    perifrastico*: bool    ## true si vino como «ir a + infinitivo»

proc aTiempo*(s: string): Tiempo =
  case s
  of "pasado": tPasado
  of "futuro": tFuturo
  else: tPresente

proc buscarIrregular*(db: DbConn, forma: string): Option[Irregular] =
  for fila in db.fastRows(sql"""
      SELECT forma, infinitivo, tiempo, persona, numero FROM es_irregular
      WHERE forma = ?""", forma):
    return some Irregular(forma: fila[0], infinitivo: fila[1], tiempo: fila[2],
                          persona: parseInt(fila[3]), numero: fila[4])
  none(Irregular)

proc deIrregular(irr: Irregular): Verbo =
  Verbo(infinitivo: irr.infinitivo, raiz: irr.infinitivo[0 ..< irr.infinitivo.len - 2],
        forma: irr.forma, persona: irr.persona, numero: irr.numero,
        tiempo: aTiempo(irr.tiempo), perifrastico: false)

proc porDesinencia*(db: DbConn, forma: string): Option[Verbo] =
  ## Recorre las desinencias de la base y se queda con el sufijo más largo que
  ## además produzca un verbo conocido. El orden del recorrido desempata a
  ## favor del presente (forma no marcada).
  var mejor: Verbo
  var mejorLargo = -1
  for d in db.desinencias():
    if d.sufijo.len == 0 or forma.len <= d.sufijo.len: continue
    if not forma.endsWith(d.sufijo): continue
    let tallo = forma[0 ..< forma.len - d.sufijo.len]
    # El futuro español se forma sobre el infinitivo entero (llegar + emos),
    # no sobre la raíz: «esperar» + «emos» = «esperaremos».
    let infinitivo = if d.tiempo == "futuro": tallo else: tallo & d.conjugacion
    if not infinitivo.endsWith(d.conjugacion): continue
    if not db.esVerbo(infinitivo): continue
    if d.sufijo.len > mejorLargo:
      mejorLargo = d.sufijo.len
      mejor = Verbo(infinitivo: infinitivo, raiz: tallo, forma: forma,
                    persona: d.persona, numero: d.numero,
                    tiempo: aTiempo(d.tiempo), perifrastico: false)
  if mejorLargo < 0: none(Verbo)
  else: some(mejor)

proc analizarVerbo*(db: DbConn, atomos: seq[Atomo], i: int): Option[Verbo] =
  ## Intenta leer el átomo i como verbo conjugado.
  if i < 0 or i >= atomos.len: return none(Verbo)
  if atomos[i].clase != atomPalabra: return none(Verbo)
  let forma = atomos[i].lexema

  # 1) «ir a + infinitivo»: futuro, con la persona y el número de «ir».
  if i + 2 < atomos.len and atomos[i+1].lexema == "a" and
     atomos[i+2].clase == atomPalabra:
    let aux = db.buscarIrregular(forma)
    if aux.isSome and aux.get.infinitivo == "ir" and
       db.esInfinitivo(atomos[i+2].lexema):
      return some Verbo(infinitivo: atomos[i+2].lexema,
                        raiz: atomos[i+2].lexema[0 ..< atomos[i+2].lexema.len - 2],
                        forma: forma & " a " & atomos[i+2].lexema,
                        persona: aux.get.persona, numero: aux.get.numero,
                        tiempo: tFuturo, perifrastico: true)

  # 2) forma irregular registrada
  let irr = db.buscarIrregular(forma)
  if irr.isSome: return some deIrregular(irr.get)

  # 3) forma regular
  db.porDesinencia(forma)

proc analizarVerbos*(db: DbConn, atomos: seq[Atomo]): seq[(int, Verbo)] =
  ## Recorre la oración y devuelve el verbo principal de cada tramo.
  var i = 0
  while i < atomos.len:
    let v = db.analizarVerbo(atomos, i)
    if v.isSome:
      result.add (i, v.get)
      # salta la perífrasis completa
      i += (if v.get.perifrastico: 3 else: 1)
    else:
      inc i
