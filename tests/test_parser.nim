## Pruebas del día 2: analizador sintáctico descendente recursivo y árbol IR.

import std/[os, strutils, unittest]
import db_connector/db_sqlite
import axios/[almacen, arbol, espanol, lexico, manual, morfologia, normalizador,
             parser, rutas, senales]

let raiz = raizProyecto()

proc baseNueva(): DbConn =
  result = abrir(":memory:")
  migrar(result)
  discard cargarManual(result, raiz / "datos" / "manual_0.7.txt")
  discard cargarEspanol(result, raiz / "datos" / "es_morfologia.txt")
  discard cargarSenales(result, raiz / "datos" / "senales_semana1.txt")

proc arbolDe(db: DbConn, texto: string): Nodo =
  let n = normalizar(texto, db.tablaNumerales())
  parsear(db, analizar(n.texto))

proc primerSujeto(o: Nodo): Nodo =
  let s = o.conRol(rSujeto)
  if s.len > 0: s[0] else: nil

proc primerObjeto(o: Nodo): Nodo =
  let s = o.conRol(rObjeto)
  if s.len > 0: s[0] else: nil

suite "parser · estructura de la oración":

  test "reconoce la pregunta por el signo de apertura":
    let db = baseNueva()
    let o = db.arbolDe("¿Cuándo van a llegar las naves?")
    check o.pregunta
    check o.negada == false
    db.close()

  test "la perífrasis «ir a + infinitivo» es un solo verbo en futuro":
    let db = baseNueva()
    let o = db.arbolDe("¿Cuándo van a llegar las naves?")
    check o.verbo != nil
    check o.verbo.infinitivo == "llegar"
    check o.verbo.tiempo == tFuturo
    check o.verbo.persona == 3
    check o.verbo.numero == "pl"
    check o.verbo.perifrastico
    db.close()

  test "el sujeto puede ir detrás del verbo":
    let db = baseNueva()
    let o = db.arbolDe("¿Cuándo van a llegar las naves?")
    check o.primerSujeto != nil
    check o.primerSujeto.glosa == "nave"
    check o.primerSujeto.plural
    db.close()

  test "el interrogativo nominal es el sujeto y el resto el objeto":
    let db = baseNueva()
    let o = db.arbolDe("¿Quién envió el mensaje?")
    check o.primerSujeto.glosa == "quién"
    check o.primerObjeto.glosa == "mensaje"
    check o.verbo.infinitivo == "enviar"
    check o.verbo.tiempo == tPasado
    db.close()

  test "«a quién» marca el objeto y el pronombre el sujeto":
    let db = baseNueva()
    let o = db.arbolDe("¿A quién escuchan ustedes?")
    check o.primerObjeto.glosa == "quién"
    check o.primerObjeto.preposicion == "a"
    check o.primerSujeto.glosa == "ustedes"
    db.close()

  test "un nominal delante del verbo es el sujeto":
    let db = baseNueva()
    let o = db.arbolDe("la criatura envió el mensaje")
    check o.primerSujeto.glosa == "criatura"
    check o.primerSujeto.determinante == "la"
    check o.primerObjeto.glosa == "mensaje"
    db.close()

  test "la negación se marca en la oración":
    let db = baseNueva()
    let o = db.arbolDe("las naves no llegaron")
    check o.negada
    check o.verbo.tiempo == tPasado
    db.close()

  test "el numeral se guarda con su valor":
    let db = baseNueva()
    let o = db.arbolDe("llegaron 2015 naves")
    check o.numeral != nil
    check o.numeral.valor == 2015
    db.close()

  test "«cuántos» es un numeral sin valor fijo":
    let db = baseNueva()
    let o = db.arbolDe("¿Cuántos mensajes envió?")
    check o.numeral != nil
    check o.numeral.valor == -1
    check o.numeral.glosa == "cuántos"
    db.close()

  test "el interrogativo adverbial no es un sintagma nominal":
    let db = baseNueva()
    let o = db.arbolDe("¿Cuándo vendrán ustedes?")
    check o.nominales.len == 1
    check o.primerSujeto.glosa == "ustedes"
    var adverbios = 0
    for h in o.hijos:
      if h.clase == nModificador and h.glosa == "cuándo": inc adverbios
    check adverbios == 1
    db.close()

suite "parser · errores con posición":

  test "una palabra desconocida informa la posición":
    let db = baseNueva()
    var capturado = false
    try:
      discard db.arbolDe("las naves cantaron")
    except ErrorSintaxis as e:
      capturado = true
      check "cantaron" in e.msg
      check e.posicion >= 0
    check capturado
    db.close()

  test "una preposición sin núcleo no rompe el analizador":
    let db = baseNueva()
    var capturado = false
    try:
      discard db.arbolDe("llegaron las naves a")
    except ErrorSintaxis as e:
      capturado = true
      check e.posicion >= 0
    check capturado
    db.close()

  test "una oración sin verbo ni sujeto se rechaza":
    let db = baseNueva()
    var capturado = false
    try:
      discard db.arbolDe("?")
    except ErrorSintaxis:
      capturado = true
    check capturado
    db.close()

  test "el volcado del árbol es legible para la traza":
    let db = baseNueva()
    let o = db.arbolDe("¿Quién envió el mensaje?")
    let texto = o.textoArbol
    check "oración · pregunta" in texto
    check "sujeto «quién»" in texto
    check "objeto «mensaje»" in texto
    check "verbo enviar · pasado · 3sg" in texto
    db.close()