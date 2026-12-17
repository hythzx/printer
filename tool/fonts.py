"""Download pinned upstream Noto CJK variable TTFs and embed static instances."""
from pathlib import Path
import tempfile
import urllib.request
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

out = Path("assets/fonts")
out.mkdir(parents=True, exist_ok=True)
sources = {
    "serif": ("985fa52c81c1d6692ccdd82bc3656e8fb932fd89", "NotoSerifSC", "Serif"),
    "sans": ("523d033d6cb47f4a80c58a35753646f5c3608a78", "NotoSansSC", ""),
}
for kind, (rev, name, folder) in sources.items():
    base = f"https://raw.githubusercontent.com/notofonts/noto-cjk/{rev}"
    with tempfile.TemporaryDirectory() as tmp:
        p = Path(tmp) / "font.ttf"
        urllib.request.urlretrieve(f"{base}/google-fonts/{name}%5Bwght%5D.ttf", p)
        for label, weight in (("regular", 400), ("bold", 700)):
            font = TTFont(p)
            instantiateVariableFont(font, {"wght": weight}, inplace=True, updateFontNames=True)
            font.save(out / f"{kind}-{label}.ttf")
            font.close()
        urllib.request.urlretrieve(f"{base}/{folder}/LICENSE" if folder else f"{base}/LICENSE", out / f"{kind}-OFL.txt")
