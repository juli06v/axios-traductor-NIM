## Pruebas de aceptación: pares dorados del Expediente AX-7.
##
## Cada par se traduce con el pipeline completo y se exige:
##   1. coincidencia exacta con la forma esperada en kethari y en ozh;
##   2. validación independiente sin errores en las dos lenguas.
##
## Los pares viven en tests/dorados/pares.txt, fuera del código, para poder
## ampliarlos sin recompilar nada más que la prueba.

import std/[os, strutils, unittest]
import db_connector/db_sqlite
import axios/[almacen, corrector, espanol, generador, lexico, manual,
             normalizador, parser, rutas, senales, validador]

let raiz = raizProyecto()

proc baseNueva(): DbConn =
  result = abrir(":memory:")
  migrar(result)
  discard cargarManual(result, raiz / "datos" / "manual_0.7.txt")
  discard cargarEspanol(result, raiz / "datos" / "es_morfologia.txt")
  discard cargarSenales(result, raiz / "datos" / "senales_semana1.txt")
  # La corrección de la semana 2 se carga con su fecha real: hoy ya está
  # vigente y «territorio reclamado» es el significado actual de «teka».
  discard cargarSenales(result, raiz / "datos" / "senales_semana2.txt",
                        "2026-11-24")

type
  CasoDorado = object
    es, kethari, ozh: string

  CorpusDorado = object
    pares: seq[CasoDorado]
    rechazos: seq[string]

proc leerCorpus(ruta: string): CorpusDorado =
  for linea in lines(ruta):
    let l = linea.strip
    if l.len == 0 or l.startsWith("#"): continue
    let campos = l.split('|')
    if campos.len == 2 and campos[0] == "RECHAZO":
      result.rechazos.add campos[1]
    elif campos.len == 3:
      result.pares.add CasoDorado(es: campos[0], kethari: campos[1],
                                  ozh: campos[2])
    else:
      raise newException(ValueError, "línea mal formada en " & ruta & ": " & l)

proc traducir(db: DbConn, texto: string):
    tuple[kethari, ozh: Traduccion, vk, vo: Validacion] =
  let n = normalizar(texto, db.tablaNumerales())
  let atomos = analizar(n.texto)
  let correcciones = corregir(atomos, db.vocabulario())
  let o = parsear(db, aplicar(atomos, correcciones))
  result.kethari = generar(db, o, "kethari")
  result.ozh = generar(db, o, "ozh")
  result.vk = validar(db, "kethari", result.kethari.texto, o)
  result.vo = validar(db, "ozh", result.ozh.texto, o)

suite "pares dorados del expediente":

  let corpus = leerCorpus(raiz / "tests" / "dorados" / "pares.txt")

  test "el corpus tiene al menos 30 pares y 2 rechazos":
    check corpus.pares.len >= 30
    check corpus.rechazos.len >= 2

  test "cada par se traduce y se valida en las dos lenguas":
    let db = baseNueva()
    for caso in corpus.pares:
      checkpoint "español: " & caso.es
      let t = traducir(db, caso.es)
      check t.kethari.texto == caso.kethari
      check t.ozh.texto == caso.ozh
      check t.vk.valido
      check t.vo.valido
    db.close()

  test "las oraciones que no se pueden traducir se rechazan":
    let db = baseNueva()
    for texto in corpus.rechazos:
      checkpoint "español: " & texto
      var rechazado = false
      try:
        discard traducir(db, texto)
      except CatchableError as e:
        rechazado = e.msg.len > 0
      check rechazado
    db.close()

  test "la corrección de la semana 2 no se aplica a ozh":
    ## La señal del día 8 sólo corrige la forma kethari. El generador debe
    ## negarse a inventar la forma ozh de «territorio reclamado».
    let db = baseNueva()
    let n = normalizar("Ellos no quieren territorios reclamados.",
                       db.tablaNumerales())
    let atomos = analizar(n.texto)
    let o = parsear(db, aplicar(atomos, corregir(atomos, db.vocabulario())))
    let tk = generar(db, o, "kethari")
    let kethariOk = tk.texto == "iresh tekaesh nuthal" and
                    validar(db, "kethari", tk.texto, o).valido
    var ozhFallo = false
    try:
      discard generar(db, o, "ozh")
    except ErrorGeneracion as e:
      ozhFallo = "ozh" in e.msg
    check kethariOk
    check ozhFallo
    db.close()
