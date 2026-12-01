## Pruebas de la tarea 1: esquema, carga del corpus y versiones del léxico.

import std/[os, strutils, unittest]
import db_connector/db_sqlite
import axios/[almacen, consultas, corpus, manual, modelo, rutas, senales]

let raiz = raizProyecto()

proc baseNueva(): DbConn =
  result = abrir(":memory:")
  migrar(result)
  discard cargarManual(result, raiz / "datos" / "manual_0.7.txt")
  discard cargarSenales(result, raiz / "datos" / "senales_semana1.txt")
  discard cargarSenales(result, raiz / "datos" / "senales_semana2.txt", "2026-11-24")

suite "esquema":
  test "migrar es idempotente":
    let db = abrir(":memory:")
    migrar(db)
    migrar(db)
    check db.getValue(sql"SELECT valor FROM meta WHERE clave = 'esquema'") == "1"

suite "carga del manual 0.7":
  test "se cargan todas las acepciones y formas del manual":
    let db = abrir(":memory:")
    migrar(db)
    let r = cargarManual(db, raiz / "datos" / "manual_0.7.txt")
    check r.version == "0.7"
    check r.acepciones == 39
    # 39 acepciones x 2 lenguas + la forma extra anir de «nosotros»
    check r.formas == 79
    check r.numerales == 10
    check r.reglas == 23
    check r.particulas == 7

  test "cargar dos veces la misma versión no duplica":
    let db = abrir(":memory:")
    migrar(db)
    discard cargarManual(db, raiz / "datos" / "manual_0.7.txt")
    let otra = cargarManual(db, raiz / "datos" / "manual_0.7.txt")
    check otra.aviso.len > 0
    check db.contar("forma") == 79

  test "el léxico quedó en la base, no en el código":
    let db = abrir(":memory:")
    migrar(db)
    discard cargarManual(db, raiz / "datos" / "manual_0.7.txt")
    check db.glosaVigente("kethari", "parn", "2026-11-20") == "paz"
    check db.formaVigente("ozh", "nave", "2026-11-20") == "gor"
    check db.formaVigente("kethari", "nosotros", "2026-11-20") == "anir"

suite "señales":
  test "la primera semana tiene 15 transmisiones":
    let db = abrir(":memory:")
    migrar(db)
    let r = cargarSenales(db, raiz / "datos" / "senales_semana1.txt")
    check r.senales == 15
    check db.contar("senal") == 15

  test "recargar el archivo no duplica señales":
    let db = abrir(":memory:")
    migrar(db)
    discard cargarSenales(db, raiz / "datos" / "senales_semana1.txt")
    let r = cargarSenales(db, raiz / "datos" / "senales_semana1.txt")
    check r.senales == 0
    check db.contar("senal") == 15

  test "la segunda semana agrega 6 transmisiones y 1 corrección":
    let db = abrir(":memory:")
    migrar(db)
    discard cargarManual(db, raiz / "datos" / "manual_0.7.txt")
    discard cargarSenales(db, raiz / "datos" / "senales_semana1.txt")
    let r = cargarSenales(db, raiz / "datos" / "senales_semana2.txt", "2026-11-24")
    check r.senales == 6
    check r.correcciones == 1
    check r.version == "0.8"
    check db.contar("senal") == 21

  test "una corrección sobre una palabra inexistente falla con un mensaje claro":
    let db = abrir(":memory:")
    migrar(db)
    expect ErrorCorpus:
      discard cargarSenales(db, raiz / "datos" / "senales_semana2.txt", "2026-11-24")

suite "versiones del léxico":
  test "la corrección cambia el significado a partir de su fecha":
    let db = baseNueva()
    check db.glosaVigente("kethari", "teka", "2026-11-23") == "tierra"
    check db.glosaVigente("kethari", "teka", "2026-11-24") == "territorio reclamado"
    check db.glosaVigente("kethari", "teka", "2027-01-01") == "territorio reclamado"

  test "la corrección es sólo de la lengua corregida":
    let db = baseNueva()
    # Ozh «mak» sigue significando tierra: la corrección fue sobre el kethari.
    check db.glosaVigente("ozh", "mak", "2026-11-24") == "tierra"

  test "el español «tierra» ya no tiene forma kethari vigente":
    let db = baseNueva()
    check db.formaVigente("kethari", "tierra", "2026-11-24") == ""
    check db.formaVigente("kethari", "territorio reclamado", "2026-11-24") == "teka"

  test "la historia completa de teka se conserva":
    let db = baseNueva()
    let formas = db.formasDePalabra("teka")
    check formas.len == 2
    check formas[0].hasta == "2026-11-24"
    check formas[1].desde == "2026-11-24"
    check formas[1].hasta == ""

  test "recargar la corrección no vuelve a aplicarla":
    let db = baseNueva()
    let r = cargarSenales(db, raiz / "datos" / "senales_semana2.txt", "2026-11-24")
    check r.correcciones == 0
    check db.contar("correccion") == 1
    check db.contar("manual") == 2

suite "numerales":
  test "kethari usa base 6 con los glifos del manual":
    let db = baseNueva()
    check db.baseNumerica("kethari") == 6
    check db.decodificarNumeral("kethari", "ra-sel") == 15
    check db.decodificarNumeral("kethari", "mok-ra") == 26
    check db.decodificarNumeral("kethari", "ti-vo") == 6
    check db.decodificarNumeral("kethari", "pai") == 5

  test "ozh usa base 10":
    let db = baseNueva()
    check db.baseNumerica("ozh") == 10
    check db.decodificarNumeral("ozh", "ois-ulo") == 15
    check db.decodificarNumeral("ozh", "sab") == 6
    check db.decodificarNumeral("ozh", "dav-sab") == 26

  test "un glifo inexistente no se inventa":
    let db = baseNueva()
    check db.decodificarNumeral("kethari", "sab") == -1
    check db.decodificarNumeral("kethari", "ra-x") == -1

suite "orden palabra":
  test "muestra el significado vigente y el histórico":
    let db = baseNueva()
    let texto = db.mostrarPalabra("teka", "2026-11-25")
    check "territorio reclamado" in texto
    check "caducó" in texto
    check "2026-11-24" in texto

  test "si se consulta antes de la corrección, la forma nueva figura como posterior":
    let db = baseNueva()
    let texto = db.mostrarPalabra("teka", "2026-11-20")
    check "vigente (2026-11-17" in texto
    check "posterior" in texto
    check "caducó" notin texto

  test "muestra las dos formas de nosotros":
    let db = baseNueva()
    let texto = db.mostrarPalabra("nosotros", "2026-11-20")
    check "anul" in texto
    check "anir" in texto
    check "ʔenka" in texto

  test "un término desconocido se informa, no se inventa":
    let db = baseNueva()
    let texto = db.mostrarPalabra("telekinesis", "2026-11-20")
    check "No hay nada registrado" in texto
