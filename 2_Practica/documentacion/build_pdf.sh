#!/bin/sh
# build_pdf.sh - Genera los PDF de la práctica 2 a partir de las fuentes Markdown.
#
#   entregables/src/*.md  ->  entregables/*.pdf     (salvo la memoria)
#   entregables/src/memoria.md  ->  entregables/memoria.docx y memoria.pdf
#
# Requisitos: pandoc y un navegador Chromium/Chrome (impresión a PDF), o bien
# un motor LaTeX (xelatex) como alternativa. La memoria se genera en Word con
# memoria_docx.py y se convierte a PDF con LibreOffice.
#   sudo apt install pandoc chromium-browser libreoffice-writer python3-docx python3-pil
set -eu
DIR=$(cd "$(dirname "$0")" && pwd)      # 2_Practica/documentacion
SRC="$DIR/entregables/src"
OUT="$DIR/entregables"
CSS="$SRC/estilo.css"
FILTRO="$SRC/include.lua"      # inserta el código de los scripts en los documentos
cd "$DIR/../.."                # raíz del repositorio: rutas de include.lua e imágenes

navegador() {
    for b in chromium chromium-browser google-chrome google-chrome-stable \
             /opt/pw-browsers/chromium-*/chrome-linux/chrome \
             /opt/pw-browsers/chromium-*/chrome-linux64/chrome; do
        command -v "$b" >/dev/null 2>&1 && { command -v "$b"; return 0; }
        [ -x "$b" ] && { echo "$b"; return 0; }
    done
    return 1
}

# Cada .md (salvo la memoria) a PDF. Las imágenes se buscan en src, en
# documentacion/ y en la raíz del repositorio.
for md in "$SRC"/*.md; do
    name=$(basename "$md" .md)
    [ "$name" = memoria ] && continue      # la memoria va en Word (abajo)
    pdf="$OUT/$name.pdf"
    echo ">>> $name.md -> $(basename "$pdf")"
    if BROWSER=$(navegador); then
        html=$(mktemp --suffix=.html)
        pandoc "$md" -s --toc --toc-depth=2 --embed-resources --css "$CSS" \
            --lua-filter "$FILTRO" --resource-path="$SRC:$DIR:." -o "$html"
        "$BROWSER" --headless --no-sandbox --disable-gpu --no-pdf-header-footer \
            --print-to-pdf="$pdf" "file://$html" 2>/dev/null
        rm -f "$html"
    else
        pandoc "$md" --toc --lua-filter "$FILTRO" --pdf-engine=xelatex -V geometry:margin=2cm \
            --resource-path="$SRC:$DIR:." -o "$pdf"
    fi
done
# Memoria: Word con el formato de la memoria de referencia y PDF desde ese Word
echo ">>> memoria.md -> memoria.docx y memoria.pdf"
python3 "$SRC/memoria_docx.py"
echo "PDF generados en $OUT"
