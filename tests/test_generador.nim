## Pruebas del generador: kethari y ozh a partir del árbol intermedio.
##
## Se verifica lo que el manual 0.7 documenta como gramática: base numérica,
## orden, plural, negación, tiempos, posesivos y preguntas. Todas esas reglas
## viven en la base; estas pruebas comprueban que el generador las respeta.

import std/[os, strutils, unittest]
import db_connector/db_sqlite
import axios/[almacen, arbol, corrector, espanol, generador, lexico, manual,
             normalizador, parser, rutas, senales]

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

proc generarTexto(db: DbConn, texto, idioma: string): string =
  generar(db, arbolDe(db, texto), idioma).texto

suite "generador · numerales":

  test "kethari escribe en base 6 con guiones":
    let db = baseNueva()
    check cifras(db, "kethari", 0) == "vo"
    check cifras(db, "kethari", 6) == "ti-vo"
    check cifras(db, "kethari", 15) == "ra-sel"
    check cifras(db, "kethari", 26) == "mok-ra"
    check cifras(db, "kethari", 2015) == "ti-sel-ti-pai-pai"
    db.close()

  test "ozh escribe en base 10 con guiones":
    let db = baseNueva()
    check cifras(db, "ozh", 15) == "ois-ulo"
    check cifras(db, "ozh", 2015) == "dav-zu-ois-ulo"
    db.close()

  test "un valor negativo no produce numeral":
    let db = baseNueva()
    check cifras(db, "kethari", -1) == ""
    db.close()

  test "no aparece un cero espurio cuando no hay numeral":
    ## El entero por defecto de un Nodo vale 0; eso no significa «cero».
    let db = baseNueva()
    let kethari = db.generarTexto("La nave llegó.", "kethari")
    check "vo" notin kethari.splitWhitespace
    db.close()

suite "generador · orden y morfología":

  test "kethari es SOV y ozh es VSO":
    let db = baseNueva()
    let kethari = db.generarTexto("La nave llegó.", "kethari")
    let ozh = db.generarTexto("La nave llegó.", "ozh")
    check kethari == "kum vinok"
    check ozh == "ʔoka sur mar gor"
    check kethari.splitWhitespace[^1] == "vinok"
    check ozh.splitWhitespace[1] == "sur"
    db.close()

  test "el plural se marca en kethari y no en ozh":
    let db = baseNueva()
    check db.generarTexto("Las naves llegaron.", "kethari") ==
      "kumesh vinok"
    check db.generarTexto("Las naves llegaron.", "ozh") ==
      "ʔoka sur mar gor"
    db.close()

  test "la negación es prefijo en kethari y partícula en ozh":
    let db = baseNueva()
    check db.generarTexto("Ellos no quieren paz.", "kethari") ==
      "iresh parn nuthal"
    let ozh = db.generarTexto("Ellos no quieren paz.", "ozh")
    check ozh.startsWith("ne ")
    check "lom" in ozh
    db.close()

  test "el pasado y el futuro usan los sufijos y partículas del manual":
    let db = baseNueva()
    check db.generarTexto("La nave llegó.", "kethari") == "kum vinok"
    check db.generarTexto("Las naves llegarán.", "kethari") ==
      "kumesh vinime"
    check db.generarTexto("La nave llegó.", "ozh").startsWith("ʔoka ")
    check db.generarTexto("Las naves llegarán.", "ozh").startsWith("venu ")
    db.close()

  test "el posesivo va antes en kethari y después en ozh":
    let db = baseNueva()
    check db.generarTexto("Mi planeta es nuestro hogar.", "kethari") ==
      "an vael anir hosk mi"
    check db.generarTexto("Mi planeta es nuestro hogar.", "ozh") ==
      "ha mar thüm ʔen beth ʔenka"
    db.close()

  test "la pregunta lleva ka al final en kethari y ʔa en el verbo en ozh":
    let db = baseNueva()
    check db.generarTexto("¿Cuándo vendrán ustedes?", "kethari") ==
      "kom ulesh vinime ka"
    check db.generarTexto("¿Cuándo vendrán ustedes?", "ozh") ==
      "venu ʔasur mar shavi wem"
    db.close()

  test "el numeral interrogativo va al final en ozh y sin cero espurio":
    let db = baseNueva()
    check db.generarTexto("¿Cuántas naves llegaron?", "kethari") ==
      "kai kumesh vinok ka"
    let ozh = db.generarTexto("¿Cuántas naves llegaron?", "ozh")
    check ozh == "ʔoka ʔasur mar gor wak"
    check "vo" notin ozh.splitWhitespace
    db.close()

  test "si falta la forma en una lengua, se rechaza en vez de inventarla":
    let db = baseNueva()
    expect ErrorGeneracion:
      discard resolver(db, "ozh", "territorio reclamado", "2026-12-02")
    db.close()
