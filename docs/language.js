// Opens a page in the visitor's own language, and shares it so that it does the
// same for the next person. What someone picks stays in their own browser.
(function () {
  var pages = ["af", "am", "ar", "bg", "bn", "ca", "cs", "da", "de", "el", "en", "en-CA", "en-GB", "es", "es-419", "et", "eu", "fa", "fi", "fil", "fr", "fr-CA", "gl", "gu", "he", "hi", "hr", "hu", "id", "is", "it", "ja", "kk", "km", "kn", "ko", "lt", "lv", "mk", "ml", "mr", "ms", "my", "nb", "ne", "nl", "or", "pa", "pl", "pt-BR", "pt-PT", "ro", "ru", "si", "sk", "sl", "sq", "sr", "sv", "sw", "ta", "te", "th", "tr", "uk", "ur", "uz", "vi", "zh-HK", "zh-Hans", "zh-Hant"];
  var here = document.documentElement.lang;
  var root = new URL(here === "en" ? "./" : "../", location.href.split(/[?#]/)[0]).href;

  // Turns a browser's language into the name of a page.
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

  // Only the main address and shared links do this. An ordinary link to one
  // language stays in it, and so does anyone who came from another page here.
  // Where nothing matches, a shared link stays in the language it was sent in.
  var open = here === "en" || /[?&]shared\b/.test(location.search);
  if (open && document.referrer.indexOf(root) !== 0) {
    var wanted = null;
    try { wanted = localStorage.getItem("language"); } catch (e) {}
    if (pages.indexOf(wanted) < 0) {
      wanted = (navigator.languages || [navigator.language || "en"]).map(page)
        .filter(function (p) { return pages.indexOf(p) >= 0; })[0];
    }
    if (wanted && wanted !== here) location.replace(root + (wanted === "en" ? "" : wanted + "/") + location.hash);
  }

  document.addEventListener("DOMContentLoaded", function () {
    document.getElementById("languages").addEventListener("click", function (e) {
      var a = e.target.closest("a");
      if (a) try { localStorage.setItem("language", a.lang); } catch (e) {}
    });

    var button = document.getElementById("share"), words = button.querySelector("span"), name = words.textContent;
    var link = root + (here === "en" ? "" : here + "/") + "?shared";
    button.hidden = false;
    function copy() {
      if (!navigator.clipboard) { prompt(name, link); return; }
      navigator.clipboard.writeText(link).then(function () {
        words.textContent = button.dataset.copied;
        setTimeout(function () { words.textContent = name; }, 3000);
      }, function () { prompt(name, link); });
    }
    button.addEventListener("click", function () {
      if (!navigator.share) { copy(); return; }
      navigator.share({ title: document.title, url: link }).catch(function (e) {
        // Closing the sheet is not a failure.
        if (e.name !== "AbortError") copy();
      });
    });
  });
})();
