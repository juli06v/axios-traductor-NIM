## Generadores de kethari y de ozh a partir del árbol intermedio.
##
## El generador NO decide gramática: el orden, los sufijos, los prefijos, las
## partículas, la base numérica y el separador se leen de la tabla `regla` y de
## la tabla `particula`. Si mañana cambia una regla, cambia una fila.
##
## Lo único que está escrito acá es el algoritmo de armado: qué bloque va en qué
## posición de la oración. Eso es el generador, no la gramática.

import std/[strutils]
import db_connector/db_sqlite
import arbol, almacen, consultas, morfologia

type
  ErrorGeneracion* = object of CatchableError

  Traduccion* = object
    idioma*: string
    texto*: string
    traza*: seq[string]

# --- Resolución de léxico ----------------------------------------------------

proc fechaDe(fecha: string): string =
  if fecha.len > 0: fecha else: hoy()

proc resolver*(db: DbConn, idioma, glosa, fecha: string): string =
  ## Palabra que `idioma` usa para `glosa` en esa fecha. Falla si no existe:
  ## inventar una palabra sería peor que rechazar la traducción.
  result = formaVigente(db, idioma, glosa, fechaDe(fecha))
  if result.len == 0:
    raise newException(ErrorGeneracion,
      "no hay forma en " & idioma & " para «" & glosa & "»")

# --- Numerales ---------------------------------------------------------------

proc glifo(db: DbConn, idioma: string, valor: int): string =
  if idioma == "kethari":
    db.getValue(sql"SELECT kethari FROM numeral WHERE valor = ?", $valor)
  else:
    db.getValue(sql"SELECT ozh FROM numeral WHERE valor = ?", $valor)

proc cifras*(db: DbConn, idioma: string, valor: int, fecha = ""): string =
  ## Escribe `valor` con los glifos de la lengua y en SU base, no en base 10.
  ## kethari 15 -> ra-sel; kethari 2015 -> ti-sel-ti-pai-pai; ozh 15 -> ois-ulo.
  if valor < 0: return ""
  let base = baseNumerica(db, idioma)
  let sep = db.regla(idioma & ".digito.separador", "-")
  if base < 2:
    raise newException(ErrorGeneracion, "base numérica inválida para " & idioma)
  var partes: seq[string]
  var v = valor
  if v == 0: partes.add glifo(db, idioma, 0)
  while v > 0:
    partes.insert(glifo(db, idioma, v mod base), 0)
    v = v div base
  for p in partes:
    if p.len == 0:
      raise newException(ErrorGeneracion,
        "falta el glifo " & idioma & " para una cifra de " & $valor)
  partes.join(sep)

# --- Bloques -----------------------------------------------------------------

proc bloqueNominal(db: DbConn, sn: Nodo, idioma, fecha: string,
                   traza: var seq[string], omitirNumeral = false): string =
  ## [posesivo] [numeral] núcleo [posesivo]
  var nucleo = resolver(db, idioma, sn.glosa, fecha)
  if sn.plural and idioma == "kethari":
    nucleo.add db.regla("kethari.sufijo.plural", "esh")

  # Sólo hay numeral si el árbol tiene un nodo numeral. El valor 0 por defecto
  # de un entero NO significa «cero»: significaría meter «vo» en cada frase.
  let num = if omitirNumeral: nil else: sn.numeral
  var numeral = ""
  if num != nil:
    if num.valor >= 0:
      numeral = cifras(db, idioma, num.valor, fecha)
    elif num.glosa.len > 0:
      numeral = resolver(db, idioma, db.canonica(num.glosa), fecha)

  var posesivo = ""
  if sn.posesivo.len > 0:
    let pronombre = db.glosaPosesivo(sn.posesivo)
    posesivo = resolver(db, idioma,
                        if pronombre.len > 0: pronombre else: sn.posesivo,
                        fecha)

  var partes: seq[string]
  let antes = db.regla(idioma & ".posesivo", "antes") == "antes"
  if antes and posesivo.len > 0: partes.add posesivo
  if numeral.len > 0: partes.add numeral
  partes.add nucleo
  if not antes and posesivo.len > 0: partes.add posesivo

  result = partes.join(" ")
  traza.add idioma & " · " & $sn.rol & " «" & sn.glosa & "» → " & result

proc bloqueVerbal(db: DbConn, o: Nodo, idioma, fecha: string): string =
  let v = o.verbo
  if v == nil: return ""
  var raiz = resolver(db, idioma, v.infinitivo, fecha)

  if idioma == "kethari":
    if o.negada:
      raiz = db.regla("kethari.prefijo.negacion", "nu") & raiz
    if v.tiempo == tPasado:
      raiz.add db.regla("kethari.sufijo.pasado", "ok")
    elif v.tiempo == tFuturo:
      raiz.add db.regla("kethari.sufijo.futuro", "ime")
    return raiz

  # ozh: verbo invariable, sin sufijos; la pregunta se antepone al verbo.
  if o.pregunta:
    raiz = db.regla("ozh.prefijo.pregunta", "ʔa") & raiz
  result = raiz

proc esInterrogativoNominal(sn: Nodo): bool =
  sn.claseGramatical == "interrogativo_nominal"

# --- Armado de la oración ----------------------------------------------------

proc generar*(db: DbConn, o: Nodo, idioma: string, fecha = ""): Traduccion =
  result.idioma = idioma
  let f = fechaDe(fecha)
  let orden = db.regla(idioma & ".orden", "SVO")

  var porRol: array[Rol, string]
  var interrogativo = ""          # en ozh va al final
  for sn in o.nominales:
    if idioma == "ozh" and esInterrogativoNominal(sn):
      interrogativo = resolver(db, idioma, sn.glosa, f)
      result.traza.add "ozh · interrogativo «" & sn.glosa & "» → " & interrogativo
      continue

    # El numeral interrogativo («cuántas naves») también va al final en ozh,
    # igual que las demás palabras interrogativas.
    let numInterrogativo =
      idioma == "ozh" and sn.numeral != nil and sn.numeral.valor < 0 and
      sn.numeral.glosa.len > 0
    if numInterrogativo:
      interrogativo = resolver(db, idioma, db.canonica(sn.numeral.glosa), f)
      result.traza.add "ozh · interrogativo «" & sn.numeral.glosa & "» → " &
                       interrogativo

    let texto = bloqueNominal(db, sn, idioma, f, result.traza,
                              omitirNumeral = numInterrogativo)
    if porRol[sn.rol].len > 0: porRol[sn.rol].add " "
    porRol[sn.rol].add texto

  var modificadores: seq[string]
  for h in o.hijos:
    if h.clase == nModificador:
      let palabra = resolver(db, idioma, h.glosa, f)
      modificadores.add palabra
      result.traza.add idioma & " · modificador «" & h.glosa & "» → " & palabra

  let verbal = bloqueVerbal(db, o, idioma, f)
  var partes: seq[string]

  if idioma == "kethari":
    # El adverbio interrogativo abre la oración (señal del día 5:
    # «kom ulesh vinime ka»).
    partes.add modificadores
    for c in orden:
      case c
      of 'S':
        if porRol[rSujeto].len > 0: partes.add porRol[rSujeto]
      of 'O':
        if porRol[rObjeto].len > 0: partes.add porRol[rObjeto]
      of 'V':
        if verbal.len > 0: partes.add verbal
      else:
        discard
    if porRol[rCircunstancial].len > 0: partes.add porRol[rCircunstancial]
    if o.pregunta: partes.add db.regla("kethari.particula.pregunta", "ka")
  else:
    # ozh: partícula de tiempo al inicio, negación delante del verbo, el verbo
    # primero (VSO), la partícula de evidencia detrás del verbo y el
    # interrogativo al final.
    var inicio: seq[string]
    if o.verbo != nil and o.verbo.tiempo == tPasado:
      inicio.add db.regla("ozh.tiempo.pasado", "ʔoka")
    elif o.verbo != nil and o.verbo.tiempo == tFuturo:
      inicio.add db.regla("ozh.tiempo.futuro", "venu")
    if o.negada: inicio.add db.regla("ozh.negacion", "ne")
    partes.add inicio

    for c in orden:
      case c
      of 'S':
        if porRol[rSujeto].len > 0: partes.add porRol[rSujeto]
      of 'O':
        if porRol[rObjeto].len > 0: partes.add porRol[rObjeto]
      of 'V':
        if verbal.len > 0:
          partes.add verbal
          let evidencia = db.regla("ozh.particula.obligatoria", "mar")
          if evidencia.len > 0: partes.add evidencia
      else:
        discard
    if porRol[rCircunstancial].len > 0: partes.add porRol[rCircunstancial]
    partes.add modificadores
    if interrogativo.len > 0: partes.add interrogativo

  result.texto = partes.join(" ")

proc generarAmbas*(db: DbConn, o: Nodo, fecha = ""): tuple[kethari, ozh: Traduccion] =
  result.kethari = generar(db, o, "kethari", fecha)
  result.ozh = generar(db, o, "ozh", fecha)
