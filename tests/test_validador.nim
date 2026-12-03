## Pruebas del validador independiente.
##
## El validador no reutiliza el generador: vuelve a leer la superficie con su
## propio analizador. Estas pruebas comprueban que acepta lo correcto y que
## detecta las alteraciones que un generador con errores produciría.

import std/[os, strutils, unittest]
import db_connector/db_sqlite
import axios/[almacen, arbol, corrector, espanol, generador, lexico, manual,
             normalizador, parser, rutas, senales, validador]

let raiz = raizProyecto()

proc baseNueva(): DbConn =
  result = abrir(":memory:")
  migrar(result)
  discard cargarManual(result, raiz / "datos" / "manual_0.7.txt")
  discard cargarEspanol(result, raiz / "datos" / "es_morfologia.txt")
  discard cargarSenales(result, raiz / "datos" / "senales_semana1.txt")

proc arbolDe(db: DbConn, texto: string): Nodo =
  let n = normalizar(texto, db.tablaNumerales())
  let atomos = analizar(n.texto)
  parsear(db, aplicar(atomos, corregir(atomos, db.vocabulario())))

proc errores(v: Validacion): seq[string] =
  for h in v.hallazgos:
    if h.nivel == "error": result.add h.mensaje

proc tieneError(v: Validacion, fragmento: string): bool =
  for e in v.errores:
    if fragmento in e: return true

suite "validador independiente · acepta":

  test "acepta las dos traducciones del generador":
    let db = baseNueva()
    let o = db.arbolDe("Las naves llegarán.")
    let t = generarAmbas(db, o)
    check validar(db, "kethari", t.kethari.texto, o).valido
    check validar(db, "ozh", t.ozh.texto, o).valido
    db.close()

  test "acepta una pregunta bien formada en las dos lenguas":
    let db = baseNueva()
    let o = db.arbolDe("¿Cuándo vendrán ustedes?")
    let t = generarAmbas(db, o)
    check validar(db, "kethari", t.kethari.texto, o).valido
    check validar(db, "ozh", t.ozh.texto, o).valido
    db.close()

suite "validador independiente · detecta":

  test "un plural que falta en kethari":
    let db = baseNueva()
    let o = db.arbolDe("Las naves llegarán.")
    let v = validar(db, "kethari", "kum vinime", o)
    check not v.valido
    check v.tieneError("plural")
    db.close()

  test "un tiempo que no coincide con el árbol":
    let db = baseNueva()
    let o = db.arbolDe("Las naves llegarán.")
    let v = validar(db, "kethari", "kumesh vinok", o)
    check not v.valido
    check v.tieneError("futuro")
    db.close()

  test "una negación que el árbol no pide":
    let db = baseNueva()
    let o = db.arbolDe("Las naves llegarán.")
    let v = validar(db, "kethari", "nukumesh vinime", o)
    check not v.valido
    check v.tieneError("negación")
    db.close()

  test "una palabra desconocida":
    let db = baseNueva()
    let o = db.arbolDe("Las naves llegarán.")
    let v = validar(db, "kethari", "kumesh vinime zzz", o)
    check not v.valido
    check v.tieneError("desconocida")
    db.close()

  test "el orden SOV roto en kethari":
    let db = baseNueva()
    let o = db.arbolDe("La nave llegó.")
    let v = validar(db, "kethari", "vinok kum", o)
    check not v.valido
    check v.tieneError("orden")
    db.close()

  test "la falta del prefijo de pregunta en ozh":
    let db = baseNueva()
    let o = db.arbolDe("¿Cuándo vendrán ustedes?")
    let v = validar(db, "ozh", "venu sur mar shavi wem", o)
    check not v.valido
    check v.tieneError("prefijo de pregunta")
    db.close()

  test "un prefijo de pregunta sin pregunta":
    let db = baseNueva()
    let o = db.arbolDe("Ellos quieren paz.")
    let v = validar(db, "ozh", "ʔalom mar oruvi ilu", o)
    check not v.valido
    check v.tieneError("sin ser pregunta")
    db.close()
