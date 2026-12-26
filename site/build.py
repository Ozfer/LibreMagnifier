#!/usr/bin/env python3
"""Writes the website in docs/, one page for each language.

Most of the words come from the app's own Localizable.xcstrings. The rest are in
text.txt. Run it again after changing either: python3 site/build.py
"""
import hashlib
import html
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
SITE = "https://ozfer.github.io/LibreMagnifier/"
REPO = "https://github.com/Ozfer/LibreMagnifier"

APP = json.loads((ROOT / "Shared/Localizable.xcstrings").read_text())["strings"]
NAMES = dict(l.split("|") for l in (ROOT / "site/names.txt").read_text().splitlines())
TEXT = {}
for line in (ROOT / "site/text.txt").read_text().splitlines():
    if line and not line.startswith("#"):
        code, *words = line.split("|")
        assert len(words) == 5, line
        TEXT[code] = words

RIGHT_TO_LEFT = {"ar", "fa", "he", "ur"}
# Where Apple can turn speech into commands. See the README.
VOICE = set("ar ca zh hr cs da nl en fi fr de el he hi hu id it ja ko ms nb pl pt ro ru sk es sv th tr uk vi".split())
# Google takes only two-letter languages, and countries but not "Latin America".
GOOGLE = {
    "fil": ["tl"],
    "es-419": ["es-" + c for c in "MX AR BO CL CO CR CU DO EC GT HN NI PA PE PR PY SV US UY VE".split()],
    "en-GB": ["en-GB", "en-AU", "en-IE", "en-IN", "en-NZ", "en-ZA"],
    "nb": ["nb", "no"],
    "zh-HK": ["zh-HK", "zh-MO"],
}

# Changes with the file, so that a browser never shows a new page with the old
# style it has kept.
STYLE = "style.css?" + hashlib.sha256((DOCS / "style.css").read_bytes()).hexdigest()[:8]
# The same sign as beside Language in the app's settings.
GLOBE = ('<svg class="globe" width="27" height="27" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true"><circle cx="12" cy="12" r="10"/>'
         '<ellipse cx="12" cy="12" rx="4.5" ry="10"/><path d="M2 12h20M4 6.5h16M4 17.5h16"/></svg>')

# Only the main address does this, so a link to one language stays in it. The
# search engines ask in English, and find the others by their own addresses.
OPEN_IN_OWN_LANGUAGE = """(function () {
  var pages = PAGES;
  // Someone who came from another page here has already chosen.
  if (document.referrer.indexOf(location.href.split(/[?#]/)[0]) === 0) return;
  function page(tag) {
    var t = tag.toLowerCase().split("-"), base = t[0];
    base = { no: "nb", nn: "nb", tl: "fil", iw: "he", "in": "id" }[base] || base;
    function has(x) { return t.indexOf(x, 1) > 0; }
    if (base === "zh" || base === "yue") {
      if (has("hans")) return "zh-Hans";
      if (has("hk") || has("mo") || base === "yue") return "zh-HK";
      return has("hant") || has("tw") ? "zh-Hant" : "zh-Hans";
    }
    if (base === "pt") return t.length === 1 || has("br") ? "pt-BR" : "pt-PT";
    if (base === "es") return t.length === 1 || has("es") ? "es" : "es-419";
    if (base === "fr") return has("ca") ? "fr-CA" : "fr";
    if (base === "en") return t.length === 1 || has("us") || has("ph") ? "en" : has("ca") ? "en-CA" : "en-GB";
    return base;
  }
  var wanted = null;
  try { wanted = localStorage.getItem("language"); } catch (e) {}
  if (pages.indexOf(wanted) < 0) {
    wanted = (navigator.languages || [navigator.language || "en"]).map(page)
      .filter(function (p) { return pages.indexOf(p) >= 0; })[0];
  }
  if (wanted && wanted !== "en") location.replace(wanted + "/" + location.hash);
})();"""
# Kept in the visitor's own browser, and sent nowhere.
REMEMBER = """document.getElementById("languages").addEventListener("click", function (e) {
  var a = e.target.closest("a");
  if (a) try { localStorage.setItem("language", a.lang); } catch (e) {}
});"""


def app(code, key):
    return APP[key]["localizations"][code]["stringUnit"]["value"]


def url(code):
    return SITE if code == "en" else f"{SITE}{code}/"


def features(code):
    """Name and explanation. Reading is left out where the app cannot read the
    language, so that no page promises what its readers would not get."""
    reads = bool(TEXT[code][2])
    yield "Simple mode", app(code, "Only zoom, light, freeze and read, with large buttons.")
    yield "Button size", app(code, "Make the buttons as large as you need.")
    if reads:
        yield "Point at words", app(code, "Point a finger just below a word or button, and it is read aloud.")
        yield "Expiry date", (app(code, "Finds the date on a package and shows it large.") + " "
                              + app(code, "Always check the date on the package itself."))
        yield "Read table", app(code, "Reads a table, bill or price list row by row.")
        yield "Find my place", app(
            code, "Tap the line where you stop reading, and it is outlined when you point the camera at that page again.")
    yield "QR codes", app(code, "Shows what a QR code or barcode says before you open it.")
    if code.split("-")[0] in VOICE:
        spoken = app(code, "Tap the microphone, then say the name of a button, such as “%1$@” or “%2$@”. "
                           "What you say stays on this device.")
        yield "Voice commands", spoken.replace("%1$@", app(code, "Zoom in")).replace("%2$@", app(code, "Freeze"))


def page(code):
    e = html.escape
    title, does, reads, store, machine = TEXT[code]
    up = "" if code == "en" else "../"
    free = app(code, "Free and open source. No ads, no purchases, no tracking. Nothing you magnify leaves your device.")
    summary = " ".join(filter(None, [does, reads, free]))
    alternates = "\n".join(
        f'<link rel="alternate" hreflang="{h}" href="{url(c)}">' for c in TEXT for h in GOOGLE.get(c, [c]))
    cards = "\n".join(f"<li><h3>{e(app(code, k))}</h3><p>{e(v)}</p></li>" for k, v in features(code))
    others = "\n".join(
        f'<li><a href="{(up or "./") if c == "en" else up + c + "/"}" lang="{c}" hreflang="{c}"'
        f'{" aria-current=" + chr(34) + "page" + chr(34) if c == code else ""}>{e(NAMES[c])}</a></li>'
        for c in sorted(TEXT, key=lambda c: NAMES[c].casefold()))
    note = f'<p>{e(machine)} <a href="{REPO}/issues/new">{e(app(code, "Report a problem"))}</a></p>' if machine else ""
    language = e(app(code, "Language"))
    own = f"<script>{OPEN_IN_OWN_LANGUAGE.replace('PAGES', json.dumps(list(TEXT)))}</script>\n" if code == "en" else ""
    return f"""<!DOCTYPE html>
<html lang="{code}" dir="{"rtl" if code in RIGHT_TO_LEFT else "ltr"}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
{own}<title>{e(title)} – LibreMagnifier</title>
<meta name="description" content="{e(summary)}">
<link rel="canonical" href="{url(code)}">
{alternates}
<link rel="alternate" hreflang="x-default" href="{SITE}">
<meta property="og:title" content="{e(title)}">
<meta property="og:description" content="{e(summary)}">
<meta property="og:image" content="{SITE}icon.png">
<meta property="og:url" content="{url(code)}">
<link rel="icon" href="{up}icon.png">
<link rel="stylesheet" href="{up}{STYLE}">
</head>
<body>
<header>
<a class="name" href="./"><img src="{up}icon.png" alt="" width="48" height="48"><span dir="ltr">LibreMagnifier</span></a>
<a class="pick" href="#languages">{GLOBE}{language}: {e(NAMES[code])}</a>
</header>
<main>
<section class="top">
<div>
<h1>{e(title)}</h1>
<p class="lead">{e(" ".join(filter(None, [does, reads])))}</p>
<p>{e(free)}</p>
<p class="store">{e(store)}</p>
<p><a class="button" href="{REPO}">{e(app(code, "Source code"))} (GitHub)</a></p>
</div>
<img class="shot" src="{up}screen.png" alt="" width="603" height="1311">
</section>
<ul class="features">
{cards}
</ul>
</main>
<nav id="languages" aria-label="{language}">
<h2>{GLOBE}{language}</h2>
<ul>
{others}
</ul>
</nav>
<footer>
{note}
<p><a href="{REPO}">{e(app(code, "Source code"))}</a> · <a href="{REPO}/blob/main/PRIVACY.md">{e(app(code, "Privacy policy"))}</a> · <a href="{REPO}/issues/new">{e(app(code, "Report a problem"))}</a></p>
</footer>
<script>{REMEMBER}</script>
</body>
</html>
"""


def main():
    assert set(TEXT) == set(APP["Freeze"]["localizations"]) == set(NAMES)
    for code in TEXT:
        folder = DOCS if code == "en" else DOCS / code
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "index.html").write_text(page(code))
    (DOCS / ".nojekyll").touch()
    (DOCS / "sitemap.xml").write_text(
        '<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
        + "".join(f"<url><loc>{url(c)}</loc></url>\n" for c in TEXT) + "</urlset>\n")
    print(len(TEXT), "pages")


if __name__ == "__main__":
    main()
