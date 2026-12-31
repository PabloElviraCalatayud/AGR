# Documentación

| Carpeta | Contenido |
|---|---|
| `entregables/` | PDF finales: **memoria completa (partes 1 y 2)** en Word y PDF, con el formato de la memoria de referencia, `como_ejecutar.txt` (instrucciones breves), guía paso a paso, requisitos punto a punto, red del laboratorio, diagramas y manual de uso |
| `entregables/src/` | Fuentes Markdown, estilos e imágenes. `memoria_docx.py` genera la memoria en Word a partir de `memoria.md` y `plantilla_memoria.docx` (estilos, fuentes y numeraciones de la memoria de referencia); `include.lua` inserta el código de los scripts |
| `enunciado/` | Enunciado de la práctica y plan de numeración del laboratorio 3103 |
| `../1_Parte/documentacion/` | Medidas en bruto de la parte 1 (consumo de la VM) |
| `../2_Parte/documentacion/` | Capturas de pantalla, verificación de la red manual e informe de pruebas del script de despliegue |

Regenerar los PDF después de editar las fuentes:

```bash
./build_pdf.sh
```
