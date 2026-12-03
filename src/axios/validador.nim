## Validador independiente de las traducciones.
##
## No usa el generador: vuelve a leer el texto de kethari u ozh con su propio
## analizador de superficie, lo compara con el árbol intermedio y verifica
## orden, morfología, numerales, partículas y palabras desconocidas.
##
## La independencia es deliberada: si el generador y el validador compartieran
## el armado, un error de los dos pasaría inadvertido.

import std/[sets, strutils]
import db_connector/db_sqlite
import arbol, almacen, consultas, morfologia

type
  Hallazgo* = object
    nivel*: string          ## "ok" o "error"
    mensaje*: string

  Validacion* = object
    idioma*: string
    texto*: string
    hallazgos*: seq[Hallazgo]
    valido*: bool

proc agregar(v: var Validacion, nivel, mensaje: string) =
  v.hallazgos.add Hallazgo(nivel: nivel, mensaje: mensaje)
  if nivel == "error": v.valido = false

proc esParticula(db: DbConn, idioma, token: string): bool =
  db.getValue(sql"""SELECT 1 FROM particula
                    WHERE idioma = ? AND palabra = ?""", idioma, token).len > 0

proc quitarSufijo(base: var string, sufijo: string, hallado: var bool): bool =
  ## Quita el sufijo una sola vez y avisa si estaba.
  if sufijo.len > 0 and base.endsWith(sufijo) and base.len > sufijo.len:
    base = base[0 ..< base.len - sufijo.len]
    hallado = true
    return true
  false

proc analizarToken(db: DbConn, idioma, token, fecha: string,
                   negada, pasado, futuro, plural: var bool): string =
  ## Devuelve la raíz de una palabra flexionada ("" si no se reconoce).
  ## Primero prueba la palabra completa: «ulesh» es un pronombre, no un plural
  ## con sufijo «esh». Sólo si no existe, se quitan las marcas.
  if glosaVigente(db, idioma, token, fecha).len > 0:
    return token

  var base = token
  if idioma == "kethari":
    let neg = db.regla("kethari.prefijo.negacion", "nu")
    if neg.len > 0 and base.startsWith(neg) and base.len > neg.len:
      base = base[neg.len .. ^1]
      negada = true
    discard quitarSufijo(base, db.regla("kethari.sufijo.pasado", "ok"), pasado)
    discard quitarSufijo(base, db.regla("kethari.sufijo.futuro", "ime"), futuro)
    discard quitarSufijo(base, db.regla("kethari.sufijo.plural", "esh"), plural)
  else:
    let preg = db.regla("ozh.prefijo.pregunta", "ʔa")
    if preg.len > 0 and base.startsWith(preg) and base.len > preg.len:
      base = base[preg.len .. ^1]

  if glosaVigente(db, idioma, base, fecha).len > 0: base else: ""

proc formaEsperada(db: DbConn, idioma, glosa, fecha: string): string =
  formaVigente(db, idioma, glosa, fecha)

proc validar*(db: DbConn, idioma, texto: string, o: Nodo,
              fecha = ""): Validacion =
  result.idioma = idioma
  result.texto = texto
  result.valido = true
  let f = if fecha.len > 0: fecha else: hoy()

  let tokens = texto.splitWhitespace
  if tokens.len == 0:
    result.agregar("error", "la traducción está vacía")
    return

  # --- Glosas que el árbol exige ver en la superficie -------------------------
  var esperadas = initHashSet[string]()
  for sn in o.nominales:
    if sn.glosa.len > 0: esperadas.incl sn.glosa
    if sn.posesivo.len > 0:
      let p = db.glosaPosesivo(sn.posesivo)
      esperadas.incl(if p.len > 0: p else: sn.posesivo)
    if sn.numeral != nil and sn.numeral.valor < 0 and sn.numeral.glosa.len > 0:
      esperadas.incl db.canonica(sn.numeral.glosa)
  if o.verbo != nil and o.verbo.infinitivo.len > 0:
    esperadas.incl o.verbo.infinitivo
  for h in o.hijos:
    if h.clase == nModificador and h.glosa.len > 0:
      esperadas.incl h.glosa

  # --- Lectura independiente de la superficie ---------------------------------
  var raices: seq[string]
  var valoresNumerales: seq[int]
  var hayNegacion, hayPasado, hayFuturo, hayPlural, hayPregunta: bool
  var palabrasDesconocidas: seq[string]

  for token in tokens:
    if esParticula(db, idioma, token):
      if idioma == "ozh":
        if token == db.regla("ozh.negacion", "ne"): hayNegacion = true
        if token == db.regla("ozh.tiempo.pasado", "ʔoka"): hayPasado = true
        if token == db.regla("ozh.tiempo.futuro", "venu"): hayFuturo = true
      else:
        if token == db.regla("kethari.particula.pregunta", "ka"): hayPregunta = true
      continue

    let valor = decodificarNumeral(db, idioma, token)
    if valor >= 0:
      valoresNumerales.add valor
      continue

    var neg, pas, fut, plu: bool
    let raiz = analizarToken(db, idioma, token, f, neg, pas, fut, plu)
    if raiz.len == 0:
      palabrasDesconocidas.add token
      continue

    hayNegacion = hayNegacion or neg
    hayPasado = hayPasado or pas
    hayFuturo = hayFuturo or fut
    hayPlural = hayPlural or plu
    raices.add raiz

  for token in palabrasDesconocidas:
    result.agregar("error", "palabra desconocida en " & idioma & ": «" & token & "»")

  # --- Cada glosa del árbol debe aparecer en la superficie --------------------
  for glosa in esperadas:
    let forma = formaEsperada(db, idioma, glosa, f)
    if forma.len == 0:
      result.agregar("error", "no hay forma para «" & glosa & "» en " & idioma)
    elif forma notin raices:
      result.agregar("error", "falta «" & glosa & "» (" & forma & ") en el texto")

  # --- Numerales ---------------------------------------------------------------
  for sn in o.nominales:
    let num = sn.numeral
    if num != nil and num.valor >= 0:
      if num.valor notin valoresNumerales:
        result.agregar("error", "el numeral " & $num.valor & " no aparece bien escrito")

  # --- Morfología verbal, negación y pregunta ---------------------------------
  if o.verbo != nil:
    case o.verbo.tiempo
    of tPasado:
      if idioma == "kethari" and not hayPasado:
        result.agregar("error", "falta el sufijo de pasado")
      if idioma == "ozh" and not hayPasado:
        result.agregar("error", "falta la partícula de pasado")
    of tFuturo:
      if idioma == "kethari" and not hayFuturo:
        result.agregar("error", "falta el sufijo de futuro")
      if idioma == "ozh" and not hayFuturo:
        result.agregar("error", "falta la partícula de futuro")
    of tPresente:
      if idioma == "kethari" and (hayPasado or hayFuturo):
        result.agregar("error", "el verbo está en presente pero lleva marca de otro tiempo")

  if o.negada and not hayNegacion:
    result.agregar("error", "la oración está negada pero no lleva negación")
  if not o.negada and hayNegacion:
    result.agregar("error", "aparece una negación que el árbol no pide")

  if o.pregunta:
    if idioma == "kethari" and not hayPregunta:
      result.agregar("error", "falta la partícula de pregunta «ka»")
    if idioma == "ozh":
      var prefijo = false
      let preg = db.regla("ozh.prefijo.pregunta", "ʔa")
      for token in tokens:
        if preg.len > 0 and token.startsWith(preg) and token.len > preg.len:
          prefijo = true
          break
      if not prefijo:
        result.agregar("error", "falta el prefijo de pregunta en el verbo")
  elif idioma == "ozh":
    let preg = db.regla("ozh.prefijo.pregunta", "ʔa")
    for token in tokens:
      if preg.len > 0 and token.startsWith(preg) and token.len > preg.len:
        result.agregar("error", "el texto lleva prefijo de pregunta sin ser pregunta")
        break

  # --- Plural de kethari -------------------------------------------------------
  if idioma == "kethari":
    for sn in o.nominales:
      if sn.plural:
        let forma = formaEsperada(db, idioma, sn.glosa, f)
        if forma.len > 0:
          let sufijo = db.regla("kethari.sufijo.plural", "esh")
          var encontrado = false
          for token in tokens:
            if token == forma & sufijo:
              encontrado = true
              break
          if not encontrado:
            result.agregar("error",
              "«" & sn.glosa & "» es plural y no lleva «" & sufijo & "»")

  # --- Orden de la oración ----------------------------------------------------
  proc indiceDe(glosa: string): int =
    let forma = formaEsperada(db, idioma, glosa, f)
    if forma.len == 0: return -1
    for k, token in tokens:
      var n, p, fu, pl: bool
      if analizarToken(db, idioma, token, f, n, p, fu, pl) == forma:
        return k
    -1

  let sujeto = o.conRol(rSujeto)
  let objeto = o.conRol(rObjeto)
  var iSujeto = -1
  var iObjeto = -1
  var iVerbo = -1
  if sujeto.len > 0 and sujeto[0].claseGramatical != "interrogativo_nominal":
    iSujeto = indiceDe(sujeto[0].glosa)
  if objeto.len > 0 and objeto[0].claseGramatical != "interrogativo_nominal":
    iObjeto = indiceDe(objeto[0].glosa)
  if o.verbo != nil:
    iVerbo = indiceDe(o.verbo.infinitivo)

  let orden = db.regla(idioma & ".orden", "SVO")
  var previo = -1
  var anterior = '-'
  for c in orden:
    var actual = -1
    case c
    of 'S': actual = iSujeto
    of 'O': actual = iObjeto
    of 'V': actual = iVerbo
    else: discard
    if actual >= 0:
      if previo >= 0 and actual < previo:
        result.agregar("error",
          "orden " & orden & " roto: " & $anterior & " antes que " & $c)
      previo = actual
      anterior = c

  if result.hallazgos.len == 0:
    result.agregar("ok", "validación independiente sin observaciones")

  result.agregar("ok", "tokens analizados: " & $tokens.len)
