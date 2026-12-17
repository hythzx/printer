"""Download pinned upstream Noto CJK variable TTFs and embed static instances."""
from pathlib import Path
import tempfile
import urllib.request
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

out = Path("assets/fonts")
out.mkdir(parents=True, exist_ok=True)
revision = "731277002495d04cd9790f1ae3eddd88ec55a887"
base = f"https://raw.githubusercontent.com/google/fonts/{revision}/ofl"
sources = {"serif": ("notoserifsc", "NotoSerifSC"), "sans": ("notosanssc", "NotoSansSC")}
for kind, (folder, name) in sources.items():
    with tempfile.TemporaryDirectory() as tmp:
        p = Path(tmp) / "font.ttf"
        url = f"{base}/{folder}/{name}%5Bwght%5D.ttf"
        print(f"Downloading {kind}: {url}", flush=True)
        urllib.request.urlretrieve(url, p)
        for label, weight in (("regular", 400), ("bold", 700)):
            font = TTFont(p)
            instantiateVariableFont(font, {"wght": weight}, inplace=True, updateFontNames=True)
            font.save(out / f"{kind}-{label}.ttf")
            font.close()
        urllib.request.urlretrieve(f"{base}/{folder}/OFL.txt", out / f"{kind}-OFL.txt")
