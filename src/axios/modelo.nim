## Modelo de datos del sistema Axios.
##
## Estos tipos son la representación en memoria de lo que vive en SQLite.
## Ningún léxico ni regla gramatical se escribe acá: sólo la forma de los datos.

type
  Idioma* = enum
    idiomaEs = "es"
    idiomaKethari = "kethari"
    idiomaOzh = "ozh"

  Clase* = object
    codigo*: string
    descripcion*: string
    admitePlural*: bool

  ## Una forma concreta en una lengua con su ventana de vigencia.
  ## La vigencia es un intervalo semiabierto [desde, hasta):
  ## una forma está vigente en `f` si `desde <= f` y (`hasta` vacío o `f < hasta`).
  Forma* = object
    id*: int
    idioma*: string
    palabra*: string
    glosa*: string          ## significado en español de esa forma
    clase*: string
    nota*: string
    preferida*: bool        ## forma que usa el generador si hay varias
    desde*: string          ## fecha ISO
    hasta*: string          ## fecha ISO o "" si sigue vigente
    origen*: string

  Numeral* = object
    valor*: int
    kethari*: string
    ozh*: string

  Senal* = object
    dia*: int
    voz*: string
    transcripcion*: string
    salida*: string
    archivo*: string

  Correccion* = object
    fecha*: string
    idioma*: string
    palabra*: string
    antes*: string
    despues*: string
    archivo*: string

  ## Lo que devuelve cada orden `cargar`, para mostrarlo en pantalla.
  ResumenCarga* = object
    tipo*: string           ## "manual" | "señales"
    archivo*: string
    version*: string
    acepciones*: int
    formas*: int
    numerales*: int
    reglas*: int
    particulas*: int
    senales*: int
    correcciones*: int
    aviso*: string

proc vigente*(f: Forma, fecha: string): bool =
  f.desde <= fecha and (f.hasta.len == 0 or fecha < f.hasta)

proc periodo*(f: Forma): string =
  if f.hasta.len == 0:
    "desde " & f.desde
  else:
    f.desde & " → " & f.hasta
