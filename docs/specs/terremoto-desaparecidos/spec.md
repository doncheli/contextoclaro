# Terremoto Venezuela 2026 — Registro de personas desaparecidas

## Objetivo
Herramienta humanitaria abierta para que, tras el terremoto del 24-jun-2026 (M7.5, Yumare),
las personas puedan **reportar**, **buscar** y **confirmar** si un familiar fue encontrado.

## Usuarios y casos de uso
- **Familiar**: publica un reporte (nombre, edad, último lugar visto, señas, foto, contacto).
  Recibe una **clave de gestión** privada para cambiar el estado oficial luego.
- **Cualquiera**: busca/filtra, abre un detalle y **aporta información** (avistamiento, pista).
- **Familiar (con clave)**: marca el caso como *encontrado a salvo*, *fallecido* o *sigue desaparecido*.
- **Comunidad**: puede **reportar** contenido inapropiado (5 flags → se oculta).

## Estados de un reporte
`missing` (desaparecido) · `found_safe` (a salvo) · `found_deceased` (fallecido).
El cambio de estado **oficial** exige la `manage_token`; cualquiera puede dejar una *pista* sin cambiar el estado.

## Reglas
- Publicar requiere **nombre** + aceptar la autorización (consentimiento de publicación con fines de búsqueda).
- El **contacto** del reportante es visible (es el canal para reunir a la familia); se advierte en el formulario.
- La `manage_token` **nunca** se expone en listados ni en el detalle público.
- No es fuente oficial: la UI remite siempre a Protección Civil (**171**).

## No-objetivos (por ahora)
- Cuentas de usuario / login. Verificación de identidad. Mensajería interna.
- Moderación avanzada con backoffice (se usa flag→auto-ocultar como MVP).

## Métricas de éxito
- Reportes publicados, % marcados como encontrados, tiempo medio hasta "encontrado".
