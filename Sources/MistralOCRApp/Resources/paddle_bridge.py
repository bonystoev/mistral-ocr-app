#!/usr/bin/env python3
"""Bridge zwischen der Swift-App und lokalem PaddleOCR (Apache 2.0).

Aufruf:  python3 paddle_bridge.py <datei> [--lang de] [--dpi 200]
Ausgabe: JSON auf stdout im Format der App-OCRResponse
         {"pages": [{"index", "markdown", "blocks": [{"type","markdown","bounding_box"}],
                     "tables": [], "dimensions": {"dpi","height","width"}}], "model", "usage_info"}

Voraussetzungen (einmalig auf dem Mac):
    python3 -m pip install --user paddleocr pypdfium2 paddlepaddle
Beim ersten Lauf werden die Modelle (~100 MB) automatisch nach ~/.paddlex geladen.
"""
import json
import os
import sys


def fail(msg: str) -> None:
    sys.stderr.write(msg + "\n")
    sys.exit(1)


def get(obj, key):
    """PaddleOCR 3.x liefert OCRResult-Objekte (Attributzugriff), ältere Versionen dicts."""
    if hasattr(obj, key):
        return getattr(obj, key)
    try:
        return obj[key]
    except Exception:
        return None


def main() -> None:
    if len(sys.argv) < 2:
        fail("usage: paddle_bridge.py <datei> [--lang de] [--dpi 200]")
    path = sys.argv[1]
    lang = "de"
    dpi = 200
    args = sys.argv[2:]
    i = 0
    while i < len(args):
        if args[i] == "--lang" and i + 1 < len(args):
            lang = args[i + 1]
            i += 2
        elif args[i] == "--dpi" and i + 1 < len(args):
            dpi = int(args[i + 1])
            i += 2
        else:
            i += 1

    if not os.path.exists(path):
        fail("Datei nicht gefunden: " + path)

    try:
        import numpy as np
        from PIL import Image
        from paddleocr import PaddleOCR
    except ImportError as e:
        fail(
            "Python-Abhaengigkeiten fehlen (%s). Einmalig installieren mit: "
            "python3 -m pip install --user paddleocr pypdfium2 paddlepaddle" % e
        )

    ext = os.path.splitext(path)[1].lower()
    pages = []  # Liste von PIL-Images
    if ext == ".pdf":
        try:
            import pypdfium2 as pdfium
        except ImportError:
            fail("pypdfium2 fehlt: python3 -m pip install --user pypdfium2")
        pdf = pdfium.PdfDocument(path)
        scale = dpi / 72.0
        for i in range(len(pdf)):
            bmp = pdf[i].render(scale=scale)
            pages.append(bmp.to_pil().convert("RGB"))
    else:
        pages.append(Image.open(path).convert("RGB"))

    try:
        ocr = PaddleOCR(lang=lang, use_textline_orientation=True, show_log=False)
    except TypeError:
        ocr = PaddleOCR(lang=lang)  # aeltere PaddleOCR-Versionen

    out = {"pages": [], "model": "paddleocr-local", "usage_info": {"pages_processed": len(pages)}}
    for idx, img in enumerate(pages):
        w, h = img.size
        result = ocr.predict(np.array(img))
        rec_texts, dt_polys = [], []
        if result:
            r = result[0]
            rec_texts = get(r, "rec_texts") or []
            dt_polys = get(r, "dt_polys") or get(r, "rec_boxes") or []
        blocks = []
        lines = []
        for text, poly in zip(rec_texts, dt_polys):
            pts = [(float(p[0]), float(p[1])) for p in poly]
            x0 = min(p[0] for p in pts)
            y0 = min(p[1] for p in pts)
            x1 = max(p[0] for p in pts)
            y1 = max(p[1] for p in pts)
            blocks.append(
                {
                    "type": "text",
                    "markdown": text,
                    "bounding_box": {
                        "top_left_x": x0,
                        "top_left_y": y0,
                        "bottom_right_x": x1,
                        "bottom_right_y": y1,
                    },
                }
            )
            lines.append(text)
        out["pages"].append(
            {
                "index": idx,
                "markdown": "\n".join(lines),
                "blocks": blocks,
                "tables": [],
                "dimensions": {"dpi": dpi, "height": h, "width": w},
            }
        )

    json.dump(out, sys.stdout, ensure_ascii=False)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
