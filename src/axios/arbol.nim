import std/[strutils]
import morfologia

type
  ClaseNodo* = enum
    nOracion = "oración"
    nSintagma = "sintagma"
    nVerbo = "verbo"
    nNumeral = "numeral"
    nModificador = "modificador"

  Rol* = enum
    rSinRol = "sin_rol"
    rSujeto = "sujeto"
    rObjeto = "objeto"
    rCircunstancial = "circunstancial"

  Nodo* = ref object
    clase*: ClaseNodo
    hijos*: seq[Nodo]
    posicion*: int

    # nOracion
    pregunta*: bool
    negada*: bool
    ## Adverbio que fija el tiempo («antes», «después»). No viaja como palabra:
    ## en kethari y ozh el tiempo es sufijo o partícula.
    forzarTiempo*: bool
    tiempoForzado*: Tiempo

    # nSintagma
    rol*: Rol
    glosa*: string
    claseGramatical*: string
    determinante*: string
    posesivo*: string
    preposicion*: string
    plural*: bool
    valor*: int

    # nVerbo
    infinitivo*: string
    tiempo*: Tiempo
    persona*: int
    numero*: string
    perifrastico*: bool

# Construccion del arbol

proc nuevo*(clase: ClaseNodo, posicion = -1): Nodo =
  Nodo(clase: clase, posicion: posicion)

proc agregar*(padre, hijo: Nodo) =
  padre.hijos.add hijo

# Consultas sobre el arbol

proc primerHijo*(n: Nodo, clase: ClaseNodo): Nodo =
  for h in n.hijos:
    if h.clase == clase: return h
  nil

proc verbo*(n: Nodo): Nodo =
  n.primerHijo(nVerbo)

proc nominales*(n: Nodo): seq[Nodo] =
  for h in n.hijos:
    if h.clase == nSintagma: result.add h

proc conRol*(n: Nodo, rol: Rol): seq[Nodo] =
  for h in n.nominales:
    if h.rol == rol: result.add h

# Busqueda recursiva

proc buscar(n: Nodo, clase: ClaseNodo): Nodo =
  for h in n.hijos:
    if h.clase == clase: return h
    result = h.buscar(clase)
    if result != nil: return result

proc numeral*(n: Nodo): Nodo =
  n.buscar(nNumeral)

# Mostrar el arbol

proc volcar(n: Nodo, nivel: int, salida: var seq[string]) =
  let pad = "  ".repeat(nivel)
  case n.clase
  of nOracion:
    var marcas = ""
    if n.pregunta: marcas.add " · pregunta"
    if n.negada: marcas.add " · negada"
    salida.add pad & "oración" & marcas
  of nSintagma:
    var extra = ""
    if n.determinante.len > 0: extra.add " det=" & n.determinante
    if n.posesivo.len > 0: extra.add " pos=" & n.posesivo
    if n.preposicion.len > 0: extra.add " prep=" & n.preposicion
    if n.plural: extra.add " plural"
    salida.add pad & $n.rol & " «" & n.glosa & "»" & extra
  of nVerbo:
    var extra = ""
    if n.perifrastico: extra.add " · perífrasis"
    salida.add pad & "verbo " & n.infinitivo & " · " & $n.tiempo & " · " &
               $n.persona & n.numero & extra
  of nNumeral:
    if n.valor >= 0:
      salida.add pad & "numeral " & $n.valor
    else:
      salida.add pad & "numeral «" & n.glosa & "» (sin valor fijo)"
  of nModificador:
    salida.add pad & "modificador «" & n.glosa & "»"
  for h in n.hijos:
    volcar(h, nivel + 1, salida)

proc textoArbol*(n: Nodo): string =
  var lineas: seq[string]
  volcar(n, 0, lineas)
  lineas.join("\n")