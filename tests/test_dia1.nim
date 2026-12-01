## Pruebas del día 1: normalizador, autómata léxico, corrector y morfología.

import std/[options, os, strutils, unittest]
import db_connector/db_sqlite
import axios/[almacen, corrector, espanol, lexico, manual, morfologia,
             normalizador, rutas, senales]

let raiz = raizProyecto()

proc baseNueva(): DbConn =
  result = abrir(":memory:")
  migrar(result)
  discard cargarManual(result, raiz / "datos" / "manual_0.7.txt")
  discard cargarEspanol(result, raiz / "datos" / "es_morfologia.txt")
  discard cargarSenales(result, raiz / "datos" / "senales_semana1.txt")

proc lexemas(atomos: seq[Atomo]): seq[string] =
  for a in atomos: result.add a.lexema

# --- Normalizador -------------------------------------------------------------

suite "normalizador":
  test "pasa a minúsculas y conserva las tildes diacríticas":
    let db = baseNueva()
    let n = normalizar("¿CUÁNDO van a llegar las naves?", db.tablaNumerales())
    check "cuándo" in n.texto
    check "cuando" notin n.texto        # la tilde no se borra (D-006)
    db.close()

  test "los números escritos con letras se convierten a valor":
    let db = baseNueva()
    let n = normalizar("Van a llegar DOS MIL QUINCE naves", db.tablaNumerales())
    check "2015" in n.texto
    check n.numeros.len == 1
    check n.numeros[0].valor == 2015
    check n.numeros[0].texto == "dos mil quince"
    db.close()

  test "un número con separador de miles no se parte en tokens":
    let db = baseNueva()
    let n = normalizar("llegaron 2.015 naves", db.tablaNumerales())
    check n.texto == "llegaron 2015 naves"
    db.close()

  test "la ñ no se convierte en n":
    let db = baseNueva()
    let n = normalizar("el año nuevo", db.tablaNumerales())
    check "año" in n.texto
    check "ano" notin n.texto
    db.close()

  test "el y él siguen siendo palabras distintas":
    let db = baseNueva()
    check normalizar("el agua", db.tablaNumerales()).texto !=
          normalizar("él agua", db.tablaNumerales()).texto
    db.close()

  test "colapsa espacios y unifica comillas tipográficas":
    let db = baseNueva()
    let n = normalizar("  dijo   “paz”   ", db.tablaNumerales())
    check "“" notin n.texto          # comilla tipográfica convertida
    check "\"" in n.texto
    check "  " notin n.texto
    db.close()

# --- Autómata léxico ----------------------------------------------------------

suite "autómata léxico":
  test "tokeniza la pregunta del expediente con sus posiciones":
    let atomos = analizar("quién envió el mensaje")
    check atomos.len == 4
    check atomos[0].lexema == "quién"
    check atomos[0].inicio == 0
    check atomos[0].fin == 5
    check atomos[1].lexema == "envió"
    check atomos[3].lexema == "mensaje"
    check atomos[3].fin == 22
    check atomos[0].clase == atomPalabra

  test "¿ y ? son dos signos separados":
    let atomos = analizar("¿quién?")
    check atomos.len == 3
    check atomos[0].clase == atomSigno
    check atomos[1].clase == atomPalabra
    check atomos[2].clase == atomSigno

  test "una palabra kethari con sufijo es un solo átomo":
    let atomos = analizar("tekaesh")
    check atomos.len == 1
    check atomos[0].lexema == "tekaesh"

  test "un número es un solo átomo":
    let atomos = analizar("2015")
    check atomos.len == 1
    check atomos[0].clase == atomNumero

  test "una palabra muy larga no rompe el autómata":
    let atomos = analizar("a".repeat(300))
    check atomos.len == 1

# --- Corrector ----------------------------------------------------------------

suite "corrector":
  test "corrige una palabra mal escrita que no está en el vocabulario":
    let db = baseNueva()
    let atomos = analizar("cuando van a llegar")
    let cs = corregir(atomos, db.vocabulario())
    var arreglado = ""
    for c in cs:
      if c.original == "cuando": arreglado = c.sugerida
    check arreglado == "cuándo"
    db.close()

  test "corrige nabes a naves":
    let db = baseNueva()
    let cs = corregir(analizar("nabes"), db.vocabulario())
    check cs.len == 1
    check cs[0].sugerida == "naves"
    db.close()

  test "una palabra válida nunca se corrige":
    let db = baseNueva()
    let cs = corregir(analizar("paz nave mensaje enviar"), db.vocabulario())
    check cs.len == 0
    db.close()

  test "las palabras de dos letras no se tocan":
    let db = baseNueva()
    let cs = corregir(analizar("xy"), db.vocabulario())
    check cs.len == 0
    db.close()

  test "aplicar deja los átomos con la sugerencia":
    let db = baseNueva()
    let atomos = analizar("nabes")
    let cs = corregir(atomos, db.vocabulario())
    check aplicar(atomos, cs)[0].lexema == "naves"
    db.close()

# --- Morfología ---------------------------------------------------------------

suite "morfología verbal":
  test "vendrán es venir, futuro, tercera del plural":
    let db = baseNueva()
    let v = db.analizarVerbo(analizar("vendrán"), 0)
    check isSome(v)
    check v.get.infinitivo == "venir"
    check v.get.tiempo == tFuturo
    check v.get.persona == 3
    check v.get.numero == "pl"
    db.close()

  test "llegarán es llegar, futuro, tercera del plural (regular)":
    let db = baseNueva()
    let v = db.analizarVerbo(analizar("llegarán"), 0)
    check isSome(v)
    check v.get.infinitivo == "llegar"
    check v.get.tiempo == tFuturo
    check v.get.numero == "pl"
    db.close()

  test "van a llegar es futuro perifrástico y no cambia el tiempo":
    let db = baseNueva()
    let v = db.analizarVerbo(analizar("van a llegar"), 0)
    check isSome(v)
    check v.get.infinitivo == "llegar"
    check v.get.tiempo == tFuturo
    check v.get.persona == 3
    check v.get.numero == "pl"
    check v.get.perifrastico
    db.close()

  test "enviaron es enviar, pasado, tercera del plural":
    let db = baseNueva()
    let v = db.analizarVerbo(analizar("enviaron"), 0)
    check isSome(v)
    check v.get.infinitivo == "enviar"
    check v.get.tiempo == tPasado
    check v.get.persona == 3
    db.close()

  test "enviamos se resuelve como presente (forma no marcada)":
    let db = baseNueva()
    let v = db.analizarVerbo(analizar("enviamos"), 0)
    check isSome(v)
    check v.get.infinitivo == "enviar"
    check v.get.tiempo == tPresente
    check v.get.persona == 1
    check v.get.numero == "pl"
    db.close()

  test "esperaremos es esperar, futuro, primera del plural":
    let db = baseNueva()
    let v = db.analizarVerbo(analizar("esperaremos"), 0)
    check isSome(v)
    check v.get.infinitivo == "esperar"
    check v.get.tiempo == tFuturo
    check v.get.persona == 1
    db.close()

  test "no vimos encuentra el verbo en la segunda posición":
    let db = baseNueva()
    let verbos = db.analizarVerbos(analizar("no vimos"))
    check verbos.len == 1
    check verbos[0][0] == 1
    check verbos[0][1].infinitivo == "ver"
    check verbos[0][1].tiempo == tPasado
    db.close()

  test "una forma inventada no se adivina":
    let db = baseNueva()
    check isNone(db.analizarVerbo(analizar("enviararon"), 0))
    db.close()
