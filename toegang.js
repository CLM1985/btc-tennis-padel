/* Eén login voor alle clubpagina's.
   Elke onderliggende pagina laadt dit script als eerste. Zonder clubsessie gaat de bezoeker naar de
   startpagina om aan te melden, en daarna terug naar de pagina waar hij was. De beveiliging zelf zit in
   de database (elke functie controleert de sessie); dit script regelt enkel de navigatie. */
(function () {
  var SLEUTEL = "btc-club-token", LADDER = "ladder_token";
  var API = "https://povgjkvmzfrhhaxfanwn.supabase.co/rest/v1/rpc/";
  var KEY = "sb_publishable_LfcbY6X1DgOBFW1rH3Umnw__RdObpur";
  function lees(k) { try { return localStorage.getItem(k); } catch (e) { return null; } }
  function wis(k) { try { localStorage.removeItem(k); } catch (e) {} try { sessionStorage.removeItem("btc-menu"); } catch (e) {} }
  function hier() {
    var d = location.pathname.split("/").filter(Boolean);
    var map = d.length && /\.html$/.test(d[d.length - 1]) ? d.slice(-2).join("/") : (d.slice(-1)[0] || "") + "/";
    return map + location.hash;
  }
  function naarLogin() {
    wis(SLEUTEL); wis(LADDER);
    location.replace("../?terug=" + encodeURIComponent(hier()));
  }
  function post(fn, args) {
    return fetch(API + fn, { method: "POST", keepalive: true, headers: { apikey: KEY, Authorization: "Bearer " + KEY, "Content-Type": "application/json" }, body: JSON.stringify(args) }).catch(function () {});
  }
  function afmelden() {
    var c = lees(SLEUTEL), l = lees(LADDER);
    var klaar = [];
    if (c) klaar.push(post("club_logout", { p_token: c }));
    if (l) klaar.push(post("ladder_logout", { p_token: l }));
    wis(SLEUTEL); wis(LADDER); wis("btc-voorbeeld");
    Promise.all(klaar).then(function () { location.href = "../"; });
  }
  /* Voorbeeldmodus ("Bekijk als rol", enkel beheerders). De rol staat op de sessie in de database;
     de browser onthoudt ze alleen om de balk te tonen. De startpagina ververst dit bij elk bezoek. */
  var VB = "btc-voorbeeld", NAMEN = { lid: "lid", kapitein: "kapitein", trainer: "trainer", hoofdcoach: "hoofdcoach", commissie: "commissielid", bestuur: "bestuurslid", communicatie: "communicatieverantwoordelijke", vrijwilliger: "vrijwilliger" };
  function zet(k, v) { try { v == null ? localStorage.removeItem(k) : localStorage.setItem(k, v); } catch (e) {} }
  function voorbeeldStop() {
    var c = lees(SLEUTEL); zet(VB, null); try { sessionStorage.removeItem("btc-menu"); } catch (e) {}
    var p = c ? post("club_voorbeeld", { p_token: c, p_rol: null }) : Promise.resolve();
    p.then(function () { location.reload(); });
  }
  function voorbeeldBalk(rol) {
    var oud = document.getElementById("btcVoorbeeld"); if (oud) oud.remove();
    if (!rol || !NAMEN[rol]) return;
    var b = document.createElement("div"); b.id = "btcVoorbeeld"; b.setAttribute("role", "status");
    b.style.cssText = "position:sticky;top:0;z-index:999;display:flex;gap:12px;align-items:center;justify-content:center;flex-wrap:wrap;"
      + "background:#C5E75A;color:#152B46;font:600 14px Montserrat,system-ui,sans-serif;padding:8px 16px;border-bottom:2px solid #435B28";
    b.innerHTML = "<span>Voorbeeld: je ziet de app als <b>" + NAMEN[rol] + "</b>. Opslaan staat uit.</span>";
    var k = document.createElement("button"); k.type = "button"; k.textContent = "Voorbeeld stoppen";
    k.style.cssText = "font:700 13px Montserrat,system-ui,sans-serif;background:#152B46;color:#F3F1E9;border:0;border-radius:6px;padding:5px 10px;cursor:pointer";
    k.addEventListener("click", voorbeeldStop); b.appendChild(k);
    (document.body ? Promise.resolve() : new Promise(function (r) { document.addEventListener("DOMContentLoaded", r); }))
      .then(function () { document.body.insertBefore(b, document.body.firstChild); });
  }
  /* Gebruik opvolgen (10/11/2026): per paginabezoek en per eerste klik op een tabblad één teller in de
     database (club_bezoek: per dag, lid, pagina, tabblad, gsm/computer). Geen IP, geen uur, geen inhoud.
     Niet in de voorbeeldmodus; de database controleert dat ook. Fouten worden genegeerd. */
  var GEZIEN = {};
  function paginaSleutel() {
    if (window.BTC_START) return "start";
    var d = location.pathname.split("/").filter(Boolean), laatste = d[d.length - 1] || "";
    var map = /\.html$/.test(laatste) ? d[d.length - 2] || "" : laatste;
    var bestand = /\.html$/.test(laatste) && laatste !== "index.html" ? laatste.replace(/\.html$/, "") : "";
    var sleutel = map === "ladder-inschrijving" && bestand === "app" ? "ladder" : (bestand ? map + "-" + bestand : map);
    return (sleutel || "start").toLowerCase().replace(/[^a-z0-9-]/g, "").slice(0, 40) || "start";
  }
  function apparaat() {
    try { return (matchMedia("(pointer: coarse)").matches && Math.min(screen.width, screen.height) < 820) || innerWidth < 640 ? "gsm" : "computer"; }
    catch (e) { return ""; }
  }
  function bezoek(onderdeel) {
    var tok = lees(SLEUTEL); if (!tok || lees(VB)) return;
    var o = String(onderdeel || "").replace(/\s+/g, " ").trim().slice(0, 40), k = paginaSleutel() + "|" + o;
    if (GEZIEN[k]) return; GEZIEN[k] = 1;
    post("club_bezoek", { p_token: tok, p_pagina: paginaSleutel(), p_onderdeel: o || null, p_apparaat: apparaat() });
  }
  document.addEventListener("click", function (e) {
    var t = e.target && e.target.closest ? e.target.closest('[role="tab"]') : null;
    if (t) bezoek(t.textContent);
  }, true);
  bezoek();

  /* Zichtbaarheid per rol (1/12/2026, Beheer → Zichtbaarheid). Elk menu, tabblad of blok met data-menu="sleutel"
     wordt verborgen als de database (club_menu) zegt dat deze sessie het niet ziet. Dit VERBERGT enkel: de
     databasefuncties blijven zelf controleren wat iemand mag. Lukt de oproep niet, dan blijft alles zoals voorheen.
     De laatste stand wordt per tabblad onthouden, zodat de pagina niet eerst alles toont en dan wegklapt. */
  var MENU = "btc-menu", PAGINA_MENU = {
    "ladder": "ladder.mijn", "ladder-inschrijving": "ladder.inschrijven", "tornooien": "tornooien", "lessen": "lessen",
    "spelerszoeker": "samen.zoeker", "whatsapp": "samen.whatsapp", "interclub": "interclub", "opstellingsplanner": "interclub.planner",
    "klassementsimulator": "interclub.simulator", "communicatie": "communicatie.canva", "commissie": "commissie",
    "interclubbijdrage": "commissie.bijdrage", "beheer": "beheer", "vrijwilligers": "vrijwilligers", "interclubplanning": "interclub.thuisplanning" };
  var menuStijl = null, menuData = null;
  /* Een pagina met meer dan één weergave (bv. lessen: leden, lesgeven, lessen opvolgen) meldt met BTC.plaats()
     bij welke knop van het hoofdmenu en welk item ze nu hoort, en wat er boven de titel moet staan. */
  var plek = null;
  function kruimelZet() {
    var a = document.querySelector(".btc-band-terug a"); if (!a) return;
    a.textContent = "← " + (plek && plek.kruimel ? plek.kruimel : "MyBTC");
    a.setAttribute("href", plek && plek.href ? plek.href : "../");
  }
  function plaats(p) { plek = p || null; kruimelZet(); knoppenTeken(); }
  function menuToepassen(m) {
    if (!m || !m.alle || !m.zichtbaar) return;
    menuData = m;
    var weg = m.alle.filter(function (k) { return m.zichtbaar.indexOf(k) < 0; });
    var css = weg.map(function (k) { return '[data-menu="' + k + '"]'; }).join(",");
    if (!menuStijl) { menuStijl = document.createElement("style"); menuStijl.id = "btcMenu"; (document.head || document.documentElement).appendChild(menuStijl); }
    menuStijl.textContent = css ? css + "{display:none!important}" : "";
    var klaar = function () { tabsHerstel(); paginaPoort(); try { document.dispatchEvent(new CustomEvent("btc-menu", { detail: m })); } catch (e) {} };
    if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", klaar);
    else klaar();
  }
  function ziet(k) { return !menuData || menuData.alle.indexOf(k) < 0 || menuData.zichtbaar.indexOf(k) >= 0; }
  function verborgen(el) { return !!el && (el.hidden || getComputedStyle(el).display === "none"); }
  // Staat het gekozen tabblad nu verborgen, kies dan het eerste zichtbare tabblad van dezelfde rij.
  function tabsHerstel() {
    document.querySelectorAll('[role="tablist"]').forEach(function (lijst) {
      var tabs = Array.prototype.slice.call(lijst.querySelectorAll('[role="tab"]'));
      var gekozen = tabs.filter(function (t) { return t.getAttribute("aria-selected") === "true"; })[0];
      if (!gekozen || !verborgen(gekozen)) return;
      var eerste = tabs.filter(function (t) { return !verborgen(t); })[0];
      if (eerste) eerste.click();
    });
  }
  // Is de pagina zelf verborgen voor deze rol: toon een korte melding in plaats van de inhoud.
  function paginaPoort() {
    if (window.BTC_START || !lees(SLEUTEL)) return;
    var k = PAGINA_MENU[paginaSleutel()]; if (!k || ziet(k)) return;
    if (document.getElementById("btcNietBeschikbaar")) return;
    var hoofd = document.querySelector("main") || document.body;
    Array.prototype.slice.call(hoofd.children).forEach(function (n) { if (!n.classList.contains("btc-band") && n.id !== "btcVoorbeeld" && n.tagName !== "SCRIPT") n.style.display = "none"; });
    var p = document.createElement("section"); p.id = "btcNietBeschikbaar";
    p.style.cssText = "max-width:640px;margin:32px auto;padding:20px;border-radius:12px;border:1px solid #DCE4D2;border-top:4px solid #C5E75A;font:15px/1.5 Montserrat,system-ui,sans-serif";
    p.innerHTML = "<h2 style=\"margin:0 0 8px;font:800 22px 'League Spartan',Arial,sans-serif\">Nog niet beschikbaar</h2><p style=\"margin:0 0 12px\">Dit onderdeel staat (nog) niet open voor jou.</p><p style=\"margin:0\"><a href=\"../\">← Naar MyBTC</a></p>";
    hoofd.appendChild(p);
  }
  function menuLaden() {
    var tok = lees(SLEUTEL); if (!tok) return;
    try { menuToepassen(JSON.parse(sessionStorage.getItem(MENU) || "null")); } catch (e) {}
    fetch(API + "club_menu", { method: "POST", headers: { apikey: KEY, Authorization: "Bearer " + KEY, "Content-Type": "application/json" }, body: JSON.stringify({ p_token: tok }) })
      .then(function (r) { return r.ok ? r.json() : null; })
      .then(function (m) {
        if (!m || m.fout || !m.alle) return;
        try { sessionStorage.setItem(MENU, JSON.stringify(m)); } catch (e) {}
        menuToepassen(m);
      })
      .catch(function () {});
  }
  // Tabbladen die later getekend worden (bv. de opstellingsplanner): opnieuw controleren na elke wijziging.
  if (window.MutationObserver) {
    var tabsWacht = null;
    new MutationObserver(function () { if (!menuData) return; clearTimeout(tabsWacht); tabsWacht = setTimeout(tabsHerstel, 150); })
      .observe(document.documentElement, { childList: true, subtree: true });
  }
  // Na aanmelden of wisselen van voorbeeldrol: de startpagina roept dit opnieuw op.
  function menuVernieuw() { try { sessionStorage.removeItem(MENU); } catch (e) {} menuLaden(); }
  menuLaden();

  /* Profielfoto (beslissingen CLM 17/12/2026): vrijwillig, enkel zichtbaar voor aangemelde leden; zonder foto: initialen.
     Foto's worden per sessie bewaard (sessionStorage) en enkel opgevraagd voor de leden die op de pagina staan.
     Alles hier faalt stil: lukt er iets niet, dan verschijnen initialen en werkt de pagina gewoon verder. */
  var FOTOS = "btc-fotos", MIJN = "btc-foto-mijn";
  function sesLees(k) { try { return JSON.parse(sessionStorage.getItem(k) || "null"); } catch (e) { return null; } }
  function sesZet(k, v) { try { sessionStorage.setItem(k, JSON.stringify(v)); } catch (e) {} }
  function initialen(naam) {
    var w = String(naam || "").trim().split(/\s+/).filter(Boolean);           // namen staan als "Achternaam Voornaam"
    if (!w.length) return "?";
    var v = w[w.length - 1], a = w.length > 1 ? w[0] : "";
    return ((v[0] || "") + (a[0] || "")).toUpperCase();
  }
  function fotoStijl() {
    if (document.getElementById("btcFotoStijl")) return;
    var st = document.createElement("style"); st.id = "btcFotoStijl";
    st.textContent = ".btc-av{display:inline-flex;align-items:center;justify-content:center;flex:none;border-radius:50%;overflow:hidden;vertical-align:middle;" +
      "background:#435B28;color:#F3F1E9;font:700 13px Montserrat,system-ui,sans-serif;letter-spacing:.02em;object-fit:cover}" +
      "img.btc-av{background:#DCE4D2}" +
      ".btc-duo{display:inline-flex;align-items:center;vertical-align:middle;margin-right:8px}.btc-duo .btc-av+.btc-av{margin-left:-9px;box-shadow:0 0 0 2px var(--surface,#FAF9F4)}" +
      ".btc-av-ring{box-shadow:0 0 0 2px var(--btc-band,#DFE7EE),0 0 0 4px #C5E75A}";
    document.head.appendChild(st);
  }
  function avatar(id, naam, maat, data) {
    fotoStijl(); maat = maat || 32;
    var stijl = 'width:' + maat + 'px;height:' + maat + 'px;font-size:' + Math.round(maat * 0.38) + 'px';
    if (data) return '<img class="btc-av" src="' + data + '" alt="" style="' + stijl + '" data-av="' + (id || "") + '">';
    return '<span class="btc-av" aria-hidden="true" style="' + stijl + '" data-av="' + (id || "") + '">' + esc(initialen(naam)) + '</span>';
  }
  function fotos(ids) {
    var tok = lees(SLEUTEL); ids = (ids || []).filter(function (x) { return x != null; }).map(Number);
    var c = sesLees(FOTOS) || {}, nodig = ids.filter(function (i) { return !(i in c); });
    if (!tok || !nodig.length) return Promise.resolve(c);
    return fetch(API + "club_fotos", { method: "POST", headers: { apikey: KEY, Authorization: "Bearer " + KEY, "Content-Type": "application/json" },
        body: JSON.stringify({ p_token: tok, p_ids: nodig.slice(0, 200) }) })
      .then(function (r) { return r.json(); })
      .then(function (m) { if (m && !m.fout) { nodig.forEach(function (i) { c[i] = m[i] || ""; }); sesZet(FOTOS, c); } return c; })
      .catch(function () { return c; });
  }
  function fotoMijn(vers) {
    var tok = lees(SLEUTEL), c = sesLees(MIJN);
    if (!tok) return Promise.resolve(null);
    if (c && !vers) return Promise.resolve(c);
    return fetch(API + "club_foto_mijn", { method: "POST", headers: { apikey: KEY, Authorization: "Bearer " + KEY, "Content-Type": "application/json" },
        body: JSON.stringify({ p_token: tok }) })
      .then(function (r) { return r.json(); })
      .then(function (m) { if (!m || m.fout) return c; var x = { id: m.id, naam: m.naam, klein: m.klein || "", groot: m.groot || "" }; sesZet(MIJN, x);
        var f = sesLees(FOTOS) || {}; f[m.id] = x.klein; sesZet(FOTOS, f); return x; })
      .catch(function () { return c; });
  }
  function fotoReset() { try { sessionStorage.removeItem(FOTOS); sessionStorage.removeItem(MIJN); } catch (e) {} }

  window.BTC = { token: lees(SLEUTEL), naarLogin: naarLogin, afmelden: afmelden, voorbeeldBalk: voorbeeldBalk, voorbeeldStop: voorbeeldStop, bezoek: bezoek,
    menuVernieuw: menuVernieuw, ziet: ziet, menu: function () { return menuData; }, plaats: plaats,
    avatar: avatar, fotos: fotos, fotoMijn: fotoMijn, fotoReset: fotoReset, initialen: initialen };
  if (window.BTC_START) return;            // startpagina: zelf aanmelden, balk via club_mij
  /* window.BTC_GEEN_ZIJBALK = 1 vóór dit script: pagina over de volle breedte, zonder MyBTC en Clubkalender. */
  var metZijbalk = !window.BTC_GEEN_ZIJBALK;
  if (window.BTC_PUBLIEK) { kop(); if (window.BTC.token) { voorbeeldBalk(lees(VB)); if (metZijbalk) zijbalk(); } }  // publieke pagina: geen doorverwijzing
  else if (!window.BTC.token) naarLogin();
  else { kop(); voorbeeldBalk(lees(VB)); if (metZijbalk) zijbalk(); }

  /* Eén kop voor alle onderliggende pagina's, in de stijl van de startpagina: lichtblauwe band over de volle
     breedte, logo, "← MyBTC", paginatitel, naam en Afmelden. De oude kop van de pagina wordt verborgen;
     paginagebonden info (status, telvenster, tornooigegevens) verhuist naar de nieuwe kop. */
  function kop() {
    var klaar = function () {
      var oud = document.querySelector("body > header, body > .wrap > header, body > .wrap > .top");
      if (!oud) return;
      var h1 = oud.querySelector("h1");
      var band = document.createElement("header"); band.className = "btc-band";
      band.innerHTML = '<div class="btc-band-wrap"><a class="btc-band-logo" href="../" aria-label="Naar MyBTC"><img class="logo-licht" src="../app/logo-btc.png" alt=""><img class="logo-donker" src="../app/logo-btc-donker.png" alt=""></a>' +
        '<div class="btc-band-tekst"><p class="btc-band-terug"><a href="../">← MyBTC</a></p><h1 class="btc-band-titel"></h1><div class="btc-band-meta"></div></div>' +
        '<a class="btc-band-foto" href="../#profiel" aria-label="Profiel en profielfoto" hidden></a>' +
        '<div class="btc-band-wie" hidden><span class="btc-band-naam"></span><button type="button" class="btc-band-af">Afmelden</button></div></div>';
      var titel = band.querySelector(".btc-band-titel");
      var zetTitel = function () { titel.textContent = h1 ? h1.textContent.trim() : document.title; };
      zetTitel();
      if (h1 && window.MutationObserver) new MutationObserver(zetTitel).observe(h1, { childList: true, characterData: true, subtree: true });
      var meta = band.querySelector(".btc-band-meta");
      ["#status", ".meta", "#naarLijst"].forEach(function (sel) {
        var el = oud.querySelector(sel); if (el && !meta.contains(el)) meta.appendChild(el);
      });
      oud.classList.add("btc-oude-kop");
      var terug = document.querySelector("body > .wrap > nav.terug"); if (terug) terug.classList.add("btc-oude-kop");
      document.body.insertBefore(band, document.body.firstChild);
      kruimelZet();
      // De band loopt altijd van rand tot rand, ook als de pagina zelf rond de body een marge of padding heeft.
      var cs = getComputedStyle(document.body);
      band.style.marginTop = "-" + (parseFloat(cs.paddingTop) + parseFloat(cs.marginTop)) + "px";
      band.style.marginLeft = "-" + (parseFloat(cs.paddingLeft) + parseFloat(cs.marginLeft)) + "px";
      band.style.marginRight = "-" + (parseFloat(cs.paddingRight) + parseFloat(cs.marginRight)) + "px";
      band.querySelector(".btc-band-af").addEventListener("click", afmelden);
      if (lees(SLEUTEL)) {
        fetch(API + "club_mij", { method: "POST", headers: { apikey: KEY, Authorization: "Bearer " + KEY, "Content-Type": "application/json" }, body: JSON.stringify({ p_token: lees(SLEUTEL) }) })
          .then(function (r) { return r.json(); })
          .then(function (m) { if (m && m.naam) { band.querySelector(".btc-band-naam").textContent = m.naam; band.querySelector(".btc-band-wie").hidden = false;
                                 try { var fa = band.querySelector(".btc-band-foto"); var zet = function (x) { fa.innerHTML = avatar(x && x.id, (x && x.naam) || m.naam, 42, x && x.klein); fa.firstChild.classList.add("btc-av-ring"); fa.hidden = false; };
                                       zet(sesLees(MIJN)); fotoMijn(true).then(function (x) { if (x) zet(x); }); } catch (e) {} }
                               if (m && m.onderdelen) knoppen(band, m.onderdelen); })
          .catch(function () {});
      }
      var st = document.createElement("style");
      st.textContent = ":root{--btc-band:#DFE7EE;--btc-band-fg:#152B46;--btc-band-groen:#435B28;--btc-band-muted:#55657A}" +
        "@media (prefers-color-scheme:dark){:root:not([data-theme=\"light\"]){--btc-band:#1B3554;--btc-band-fg:#F3F1E9;--btc-band-groen:#C5E75A;--btc-band-muted:#A3B1C1}}" +
        ":root[data-theme=\"dark\"]{--btc-band:#1B3554;--btc-band-fg:#F3F1E9;--btc-band-groen:#C5E75A;--btc-band-muted:#A3B1C1}" +
        ".btc-oude-kop{display:none!important}" +
        ".btc-band{display:block;box-sizing:border-box;align-self:stretch;background:var(--btc-band);color:var(--btc-band-fg);font:15px/1.5 Montserrat,system-ui,sans-serif;margin-bottom:20px}" +
        ".btc-band-wrap{max-width:1600px;margin:0 auto;display:flex;gap:16px;align-items:center;padding:20px max(16px,env(safe-area-inset-right,0px)) 22px max(16px,env(safe-area-inset-left,0px))}" +
        ".btc-band-logo img{display:block;width:44px;height:auto}.btc-band-logo .logo-donker{display:none}" +
        ":root[data-theme=dark] .btc-band-logo .logo-licht{display:none}:root[data-theme=dark] .btc-band-logo .logo-donker{display:block}" +
        "@media (prefers-color-scheme:dark){:root:not([data-theme=light]) .btc-band-logo .logo-licht{display:none}:root:not([data-theme=light]) .btc-band-logo .logo-donker{display:block}}" +
        ".btc-band-tekst{flex:1;min-width:0}" +
        ".btc-band-terug{margin:0 0 6px;font-size:12px;letter-spacing:.2em;text-transform:uppercase}" +
        ".btc-band-terug a{color:var(--btc-band-groen);text-decoration:none;font-weight:600}.btc-band-terug a:hover{text-decoration:underline}" +
        ".btc-band-titel{font:800 clamp(22px,5vw,40px)/.95 'League Spartan','Arial Narrow',Arial,sans-serif;margin:0;text-transform:uppercase;color:var(--btc-band-fg);letter-spacing:0;overflow-wrap:anywhere;hyphens:auto}" +
        ".btc-band-titel::after{content:'';display:block;width:28px;height:3px;background:#C5E75A;border-radius:2px;margin-top:8px}" +
        ".btc-band-meta{display:flex;flex-wrap:wrap;gap:4px 14px;margin-top:8px;font-size:13px;color:var(--btc-band-muted)}.btc-band-meta:empty{display:none}" +
        ".btc-band-meta .wie,.btc-band-meta #wie{display:none!important}.btc-band-meta .meta{display:flex;flex-wrap:wrap;gap:4px 14px;margin:0}" +
        ".btc-band-meta a{color:var(--btc-band-groen);font-weight:600}" +
        ".btc-band-wie{font-size:14px;text-align:right;display:grid;gap:4px;justify-items:end}" +
        ".btc-band-af{background:none;border:0;padding:0;font:600 14px Montserrat,system-ui,sans-serif;color:var(--btc-band-groen);text-decoration:underline;cursor:pointer}" +
        "@media (max-width:560px){.btc-band-wrap{flex-wrap:wrap}.btc-band-wie{text-align:left;justify-items:start;width:100%}}" +
        ".btc-band-foto{display:flex;flex:none;border-radius:50%;text-decoration:none}.btc-band-foto:focus-visible{outline:3px solid var(--btc-band-groen);outline-offset:3px}" +
        "@media (min-width:1024px){.btc-band-foto{margin-left:14px;padding-left:18px;border-left:1px solid rgba(21,43,70,.15);border-radius:0}.btc-band-foto .btc-av{border-radius:50%}.btc-band-wie{margin-left:12px!important}}" +
        "@media (max-width:1023px){.btc-band{position:relative}.btc-band-wie{display:none!important}.btc-band-foto{position:absolute;top:16px;right:max(16px,env(safe-area-inset-right,0px))}.btc-band-tekst{padding-right:56px}}";
      document.head.appendChild(st);
    };
    if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", klaar); else setTimeout(klaar, 0);
  }

  /* Knoppenbalk op elke pagina (7/12/2026), zoals op de startpagina: Start · Competitie · Spelen · Lessen ·
     Clubwerking · Profiel. Pc: in de kopband; een klik op een knop met pagina's opent een paneel om rechtstreeks te
     navigeren. Gsm: balk onderaan; een tik gaat naar dat tabblad op de startpagina. Een knop verschijnt enkel als er
     voor deze persoon iets achter zit (rol uit club_mij én zichtbaarheid uit club_menu). Verbergt enkel. */
  var GROEPEN = [
    { t: "start", n: "Start" },
    { t: "competitie", n: "Competitie", p: [
      { k: "interclub", o: "interclub", n: "Interclub", u: "interclub/", d: "Kalender, uitslagen en je ploegen",
        subs: [["interclub.voorjaar", "Inschrijven"], ["interclub.kalender", "Kalender"], ["interclub.resultaten", "Uitslagen"], ["interclub.mijn", "Mijn ploegen"], ["interclub.eindronde", "Eindronde"]] },
      { k: "tornooien", n: "Tornooien", u: "tornooien/", d: "Alle interne BTC-padeltornooien" },
      { k: "interclub.planner", o: "ploegen", n: "Opstellingsplanner", u: "opstellingsplanner/", d: "Opstellingen per speeldag voor je eigen ploeg", pg: "opstellingsplanner" },
      { k: "interclub.simulator", n: "Klassementsimulator", u: "klassementsimulator/", d: "Wat doen je uitslagen met je klassement?" }] },
    { t: "spelen", n: "Spelen", p: [
      { k: "ladder.mijn", n: "Mijn ladder", u: "ladder-inschrijving/app.html", d: "Wedstrijden, agenda en stand", pg: "ladder" },
      { k: "ladder.inschrijven", n: "Ladder: inschrijven", u: "ladder-inschrijving/", d: "Schrijf je duo in voor de padelladder", ladder: 1, pg: "ladder-inschrijving" },
      { k: "samen.whatsapp", n: "WhatsApp-groepen", u: "whatsapp/", d: "De groepen op jouw niveau" },
      { k: "samen.zoeker", n: "Spelerszoeker", u: "spelerszoeker/", d: "Plaats een oproep of doe mee" }] },
    { t: "lessen", n: "Lessen", p: [
      { k: "lessen", n: "Padellessen", u: "lessen/", d: "Groepsles of individuele les, op jouw niveau",
        subs: [["lessen.groep", "Groepslessen"], ["lessen.prive", "Privéles"], ["lessen.mijn", "Mijn lessen"]] }] },
    /* Clubwerking (10/12/2026): ingedeeld in domeinen (dom), in deze volgorde: Interclub, Tornooien, Ladder, Lessen,
       Commissie, Communicatie, Beheer. Een domein zonder zichtbare pagina's verschijnt niet. Tornooien en Ladder
       hebben nog geen beheerpagina: voeg ze hier toe met dom "Tornooien" of "Ladder" zodra die er is. */
    { t: "clubwerking", n: "Clubwerking", p: [
      { k: "interclub.overzicht", o: "interclub_beheer", dom: "Interclub", n: "Inschrijvingen interclub", u: "interclub/#overzicht", d: "Overzicht, status en export", pg: "-" },
      { k: "interclub.thuisplanning", o: "interclub_beheer", dom: "Interclub", n: "Planning thuiswedstrijden", u: "interclubplanning/", d: "Aanvangsuren, Elit en terreinen per speelweekend" },
      { k: "commissie.bijdrage", o: "commissie", dom: "Interclub", n: "Interclubbijdrage", u: "interclubbijdrage/", d: "Simulatie per ploeg" },
      { k: "vrijwilligers", o: "vrijwilligers", dom: "Tornooien", n: "Vrijwilligers", u: "vrijwilligers/", d: "Shifts op onze tornooien: inschrijven en planning" },
      { k: "lessen.trainer", o: "trainer", dom: "Lessen", n: "Lesgeven", u: "lessen/#lesgeven", d: "Aanvragen, lesmomenten, agenda en je beschikbaarheid", pg: "-" },
      { k: "lessen.overzicht", o: "hoofdcoach", dom: "Lessen", n: "Lessen opvolgen", u: "lessen/#opvolgen", d: "Opvolging, cijfers, deelnemers en financieel", pg: "-" },
      { k: "commissie", o: "commissie", dom: "Commissie", n: "Vergaderingen", u: "commissie/", d: "Agenda, verslagen, acties en beslissingen" },
      { k: "communicatie", o: "communicatie", dom: "Communicatie", n: "Posts voor Canva", u: "communicatie/", d: "Interclubdata voor sociale media" },
      { k: "uitrol", n: "Uitrol clubapp", u: "uitrol/", d: "Planning in golven en communicatiemomenten" },
      { k: "beheer.leden", o: "beheer", dom: "Beheer", n: "Leden en rollen", u: "beheer/", d: "Codes, rollen, kapiteins en logboek" },
      { k: "beheer.ledenlijst", o: "beheer", dom: "Beheer", n: "Ledenlijst", u: "beheer/#ledenlijst", d: "Alle leden met klassement tennis en padel", pg: "-" },
      { k: "beheer.zichtbaarheid", o: "beheer", dom: "Beheer", n: "Zichtbaarheid", u: "beheer/#zichtbaarheid", d: "Wat elke rol ziet", pg: "-" },
      { k: "beheer.gebruik", o: "beheer", dom: "Beheer", n: "Gebruik", u: "beheer/#gebruik", d: "Hoe de app gebruikt wordt", pg: "-" }] },
    { t: "profiel", n: "Profiel" }];
  var ICOON = {
    start: '<path d="M3 11l9-7 9 7v9a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z"/>',
    competitie: '<path d="M8 4h8v5a4 4 0 0 1-8 0z"/><path d="M12 13v4M8 21h8M16 6h3a2 2 0 0 1-2 4M8 6H5a2 2 0 0 0 2 4"/>',
    spelen: '<circle cx="9" cy="8" r="3"/><circle cx="17" cy="9" r="2.5"/><path d="M3 20c0-3.3 2.7-6 6-6s6 2.7 6 6M15 14.5c3 0 6 2 6 5.5"/>',
    lessen: '<path d="M2 9l10-5 10 5-10 5z"/><path d="M6 11v5c3 2 9 2 12 0v-5"/>',
    clubwerking: '<rect x="3" y="7" width="18" height="13" rx="2"/><path d="M9 7V5a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v2M3 13h18"/>',
    profiel: '<circle cx="12" cy="8" r="4"/><path d="M4 21c0-4.4 3.6-8 8-8s8 3.6 8 8"/>' };
  var ladderOpen = false, knopOnd = null, knopBand = null;
  function knoppen(band, ond) {
    knopOnd = ond; knopBand = band;
    if (!document.getElementById("btcTabStijl")) {
      var st = document.createElement("style"); st.id = "btcTabStijl";
      st.textContent =
        ".btc-tabs{display:none}" +
        ".btc-tabs a,.btc-tabs button{display:flex;flex-direction:column;align-items:center;justify-content:center;gap:3px;background:none;border:0;cursor:pointer;position:relative;text-decoration:none;" +
          "font:600 11px Montserrat,system-ui,sans-serif;color:var(--btc-band-muted);min-height:52px;padding:6px 0 4px}" +
        ".btc-tabs svg{width:22px;height:22px}" +
        ".btc-tabs [aria-current=page]{color:var(--btc-band-fg)}" +
        ".btc-tabs [aria-current=page]::after{content:'';position:absolute;bottom:0;width:22px;height:3px;border-radius:2px;background:#C5E75A}" +
        ".btc-tabs a:focus-visible,.btc-tabs button:focus-visible{outline:2px solid var(--btc-band-groen);outline-offset:-2px;border-radius:8px}" +
        ".btc-tabs .btc-tstip{position:absolute;top:6px;left:calc(50% + 6px);width:9px;height:9px;border-radius:50%;background:#435B28;border:2px solid #C5E75A}" +
        "@media (max-width:1023px){body.btc-met-tabs{padding-bottom:calc(72px + env(safe-area-inset-bottom,0px))!important}" +
          ".btc-tabs{display:flex;position:fixed;left:0;right:0;bottom:0;z-index:50;background:var(--btc-band);border-top:1px solid rgba(21,43,70,.12);" +
          "padding:2px max(4px,env(safe-area-inset-right,0px)) calc(6px + env(safe-area-inset-bottom,0px)) max(4px,env(safe-area-inset-left,0px))}" +
          ".btc-tabs>*{flex:1;min-width:0}}" +
        "@media (max-width:400px){.btc-tabs a,.btc-tabs button{font-size:10px;letter-spacing:-.01em}}" +
        "@media (min-width:1024px){.btc-tabs{display:flex;gap:2px;align-items:center;margin-left:auto}" +
          ".btc-tabs a,.btc-tabs button{min-width:84px;padding:6px 10px 10px;font-size:13px;border-radius:10px}" +
          ".btc-tabs a:hover,.btc-tabs button:hover,.btc-tabs [aria-expanded=true]{color:var(--btc-band-fg);background:rgba(21,43,70,.07)}" +
          ".btc-tabs [aria-current=page]::after{bottom:2px}" +
          ".btc-band-tekst{flex:0 1 auto}.btc-band-wie{margin-left:18px}}" +
        ".btc-paneel{position:absolute;z-index:60;width:380px;max-width:calc(100vw - 32px);background:var(--surface,#fff);color:var(--fg,#152B46);border:1px solid var(--line,#DED7C8);border-radius:12px;" +
          "box-shadow:0 12px 32px rgba(21,43,70,.16);padding:8px;display:grid;gap:2px;font:15px/1.5 Montserrat,system-ui,sans-serif;max-height:calc(100vh - 32px);overflow-y:auto}" +
        ".btc-pn-dom{margin:8px 12px 0;font:700 12px 'League Spartan','Arial Narrow',Arial,sans-serif;letter-spacing:.1em;text-transform:uppercase;color:var(--btc-band-groen)}.btc-pn-dom:first-child{margin-top:4px}" +
        ".btc-paneel[hidden]{display:none}" +
        ".btc-pn{display:grid;gap:1px;padding:10px 12px;border-radius:8px;color:inherit;text-decoration:none}" +
        ".btc-pn b{display:flex;flex-wrap:wrap;align-items:center;gap:6px 8px;font-size:15px}.btc-pn span{color:var(--muted,#55657A);font-size:13px}" +
        ".btc-pn:hover,.btc-pn:focus-visible{background:var(--bg,#F3F1E9);outline:none}.btc-pn:focus-visible{box-shadow:inset 0 0 0 2px var(--btc-band-groen)}" +
        ".btc-pn[aria-current=page] b::before{content:'';width:6px;height:6px;border-radius:50%;background:var(--btc-band-groen)}" +
        ".btc-nieuw{font:700 11px Montserrat,system-ui,sans-serif;border:1px solid var(--btc-band-groen);color:var(--btc-band-groen);border-radius:999px;padding:1px 8px}" +
        ".btc-pn-alles{margin-top:4px;border-top:1px solid var(--line,#DED7C8);padding:10px 12px 6px;font:600 13px Montserrat,system-ui,sans-serif;color:var(--btc-band-groen);text-decoration:none}" +
        ".btc-pn-alles:hover,.btc-pn-alles:focus-visible{text-decoration:underline;outline:none}";
      document.head.appendChild(st);
    }
    if (!ladderOpen && !knoppen.ladderGevraagd) {
      knoppen.ladderGevraagd = 1;
      fetch(API + "ladder_config", { method: "POST", headers: { apikey: KEY, Authorization: "Bearer " + KEY, "Content-Type": "application/json" }, body: "{}" })
        .then(function (r) { return r.json(); }).then(function (c) { ladderOpen = !!(c && c.inschrijving_open); if (ladderOpen) knoppenTeken(); }).catch(function () {});
    }
    knoppenTeken();
  }
  function itemZichtbaar(x) { return (!x.o || knopOnd[x.o]) && ziet(x.k) && (!x.ladder || ladderOpen); }
  function groepItems(g) { return (g.p || []).filter(itemZichtbaar); }
  function hierGroep() {
    if (plek && plek.groep) return plek.groep;
    var pg = paginaSleutel(), uit = null;
    GROEPEN.forEach(function (g) { (g.p || []).forEach(function (x) { if ((x.pg || x.u.split("/")[0]) === pg && !uit) uit = g.t; }); });
    return uit;
  }
  function knoppenTeken() {
    var band = knopBand, ond = knopOnd; if (!band || !ond) return;
    var nav = band.querySelector(".btc-tabs");
    if (!nav) {
      nav = document.createElement("nav"); nav.className = "btc-tabs"; nav.setAttribute("aria-label", "Hoofdmenu");
      band.querySelector(".btc-band-wrap").insertBefore(nav, band.querySelector(".btc-band-foto") || band.querySelector(".btc-band-wie"));
      var pn = document.createElement("div"); pn.className = "btc-paneel"; pn.id = "btcPaneel"; pn.hidden = true; document.body.appendChild(pn);
      // Een link naar een andere weergave van dezelfde pagina (bv. lessen/#lesgeven) herlaadt niet: paneel zelf sluiten.
      pn.addEventListener("click", function (e) { if (e.target.closest("a")) setTimeout(paneelSluit, 0); });
      nav.addEventListener("click", function (e) {
        var b = e.target.closest("button[data-groep]"); if (!b) return;
        e.stopPropagation(); paneelWissel(b);
      });
      document.addEventListener("click", function (e) { if (!pn.hidden && !e.target.closest("#btcPaneel")) paneelSluit(); });
      document.addEventListener("keydown", function (e) {
        if (e.key !== "Escape" || pn.hidden) return;
        var b = nav.querySelector('[aria-expanded="true"]'); paneelSluit(); if (b) b.focus();
      });
      addEventListener("resize", paneelSluit);
      document.body.classList.add("btc-met-tabs");
    }
    var hier = hierGroep(), nieuw = (menuData && menuData.nieuw) || [];
    nav.innerHTML = GROEPEN.map(function (g) {
      var items = groepItems(g);
      if (g.p && !items.length) return "";
      var svg = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + ICOON[g.t] + "</svg>";
      var stip = items.some(function (x) { return nieuw.indexOf(x.k) >= 0 || (x.subs || []).some(function (s) { return nieuw.indexOf(s[0]) >= 0 && ziet(s[0]); }); }) ? '<span class="btc-tstip" aria-hidden="true"></span>' : "";
      var cur = g.t === hier ? ' aria-current="page"' : "";
      var href = g.t === "start" ? "../" : "../#" + g.t;
      // Gsm: gewone link naar het tabblad op de startpagina. Pc: knop met paneel (de link blijft als terugval).
      return g.p
        ? '<button type="button" data-groep="' + g.t + '" data-href="' + href + '" aria-haspopup="true" aria-expanded="false"' + cur + ">" + svg + g.n + stip + "</button>"
        : '<a href="' + href + '"' + cur + ">" + svg + g.n + "</a>";
    }).join("");
  }
  function paneelSluit() {
    var pn = document.getElementById("btcPaneel"); if (pn) pn.hidden = true;
    document.querySelectorAll('.btc-tabs [aria-expanded="true"]').forEach(function (b) { b.setAttribute("aria-expanded", "false"); });
  }
  function paneelWissel(b) {
    var t = b.getAttribute("data-groep");
    if (!matchMedia("(min-width:1024px)").matches) { location.href = b.getAttribute("data-href"); return; }
    var pn = document.getElementById("btcPaneel"), was = !pn.hidden && pn.getAttribute("data-voor") === t;
    paneelSluit(); if (was) return;
    var g = GROEPEN.filter(function (x) { return x.t === t; })[0], nieuw = (menuData && menuData.nieuw) || [], pg = paginaSleutel();
    var vorigDom = null;
    pn.innerHTML = groepItems(g).map(function (x) {
      var kopje = x.dom && x.dom !== vorigDom ? '<p class="btc-pn-dom">' + esc(x.dom) + "</p>" : ""; vorigDom = x.dom || vorigDom;
      var subs = (x.subs || []).filter(function (s) { return ziet(s[0]); }), d = subs.length ? subs.map(function (s) { return s[1]; }).join(" · ") : x.d;
      var isNieuw = nieuw.indexOf(x.k) >= 0 || subs.some(function (s) { return nieuw.indexOf(s[0]) >= 0; });
      var cur = (plek && plek.item ? x.k === plek.item : (x.pg || x.u.split("/")[0]) === pg) ? ' aria-current="page"' : "";
      return kopje + '<a class="btc-pn" href="../' + esc(x.u) + '"' + cur + "><b>" + esc(x.n) + (isNieuw ? ' <span class="btc-nieuw">Nieuw</span>' : "") + "</b><span>" + esc(d) + "</span></a>";
    }).join("") + '<a class="btc-pn-alles" href="' + b.getAttribute("data-href") + '">Alles in ' + g.n + " tonen</a>";
    pn.setAttribute("data-voor", t); pn.hidden = false; b.setAttribute("aria-expanded", "true");
    var r = b.getBoundingClientRect(), w = pn.offsetWidth;
    pn.style.top = (r.bottom + scrollY + 6) + "px";
    pn.style.left = Math.max(16, Math.min(r.left + scrollX + r.width / 2 - w / 2, document.documentElement.clientWidth - w - 16)) + "px";
    var eerste = pn.querySelector("a"); if (eerste) eerste.focus({ preventScroll: true });
  }
  document.addEventListener("btc-menu", function () { knoppenTeken(); });

  /* Pc-indeling voor de onderliggende pagina's (vanaf 1024 px, enkel aangemeld):
     links altijd MyBTC en Clubkalender (360 px), rechts de pagina zelf. Een pagina met <body data-zonder-zijbalk>
     krijgt geen zijbalk en gebruikt de volle breedte. Op smallere schermen
     verandert er niets: de zijbalk is dan verborgen en de inhoud staat zoals voorheen. */
  function zijbalk() {
    var klaar = function () {
      var body = document.body, wrap, kop = null, inhoudBron;
      if (body.hasAttribute("data-zonder-zijbalk")) return;               // brede pagina's (bv. vrijwilligers) zonder MyBTC en kalender
      var hoofd = document.querySelector("main > .wrap");
      if (hoofd) { wrap = hoofd; inhoudBron = hoofd; }                       // kop en inhoud elk in een eigen .wrap
      else { wrap = document.querySelector("body > .wrap"); if (!wrap) return;
             kop = wrap.querySelector(":scope > header, :scope > .top"); inhoudBron = wrap; }
      var raster = document.createElement("div"); raster.className = "btc-raster";
      var zij = document.createElement("aside"); zij.className = "btc-zij"; zij.setAttribute("aria-label", "MyBTC en clubkalender");
      var inhoud = document.createElement("div"); inhoud.className = "btc-inhoud";
      Array.prototype.slice.call(inhoudBron.childNodes).forEach(function (n) {
        if (n === kop || (n.nodeType === 1 && (n.matches("nav.terug") || n.tagName === "SCRIPT"))) return;
        inhoud.appendChild(n);
      });
      zij.innerHTML = kaart("week", "MyBTC", '<span class="btc-sub" id="btcWeekSub">' + dagenTekst(dagen()) + '</span>',
          '<div id="btcWeekTe" hidden><p class="btc-groep">Te doen</p><div class="btc-lijst" id="btcWeekTeLijst"></div></div>' +
          '<div id="btcWeekPlan" hidden><p class="btc-groep">Gepland</p><div class="btc-lijst" id="btcWeekPlanLijst"></div></div>' +
          '<p class="btc-noot" id="btcWeekNoot">Laden…</p>') +
        kaart("kalender", "Clubkalender", "", '<p class="btc-noot">Hier komen binnenkort de belangrijke clubdata.</p>');
      raster.appendChild(zij); raster.appendChild(inhoud); inhoudBron.appendChild(raster);
      body.classList.add("btc-indeling");
      stijl(); inklappen(zij); laadWeek();
    };
    if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", klaar); else setTimeout(klaar, 0);
  }
  var PIJL = '<svg viewBox="0 0 16 16" width="16" height="16" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 6l4 4 4-4"/></svg>';
  function kaart(id, titel, extra, inhoud) {
    return '<section class="btc-kaart" data-btc-kl="' + id + '" data-menu="' + (id === "week" ? "mybtc" : id) + '" aria-label="' + titel + '"><div class="btc-kop"><h2>' + titel + '</h2>' + extra +
      '<button type="button" class="btc-knop" aria-expanded="true" aria-label="Dichtklappen: ' + titel + '">' + PIJL + '</button></div>' +
      '<div class="btc-body">' + inhoud + '</div></section>';
  }
  function staat() { try { return JSON.parse(localStorage.getItem("btc-kl") || "null") || {}; } catch (e) { return {}; } }
  function inklappen(zij) {
    zij.querySelectorAll("[data-btc-kl]").forEach(function (k) {
      var id = k.getAttribute("data-btc-kl"), b = k.querySelector(".btc-knop"), titel = k.getAttribute("aria-label");
      var zet = function (d) { k.classList.toggle("dicht", d); b.setAttribute("aria-expanded", String(!d)); b.setAttribute("aria-label", (d ? "Openklappen: " : "Dichtklappen: ") + titel); };
      zet(!!staat()[id]);
      b.addEventListener("click", function () { var s = staat(); s[id] = !s[id]; try { localStorage.setItem("btc-kl", JSON.stringify(s)); } catch (e) {} zet(s[id]); });
    });
  }
  function dagen() { var d = 7; try { d = parseInt(localStorage.getItem("btc-dagen"), 10) || 7; } catch (e) {} return [3, 7, 14, 30].indexOf(d) >= 0 ? d : 7; }
  function dagenTekst(d) { return d === 7 ? "komende week" : d === 14 ? "komende 2 weken" : d === 30 ? "komende maand" : "komende " + d + " dagen"; }
  function esc(t) { return String(t == null ? "" : t).replace(/[&<>"]/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]; }); }
  function link(u) { if (!u) return "#"; return /^(https?:|\/|#|\.\.\/)/.test(u) ? u : "../" + u; }
  var SOORT = { interclub: "Interclub", les: "Les", ladder: "Ladder", commissie: "Commissie", vrijwilliger: "Vrijwilliger" };
  function wk(x) {
    var dag = "", uur = "";
    if (x.wanneer) { var d = new Date(x.wanneer); dag = d.toLocaleDateString("nl-BE", { weekday: "short" }).replace(".", ""); uur = d.toLocaleDateString("nl-BE", { day: "numeric", month: "numeric" }) + " " + x.wanneer.slice(11, 16); }
    return '<a class="btc-wk' + (x.thuis ? " thuis" : "") + '" href="' + esc(link(x.url)) + '"><div class="btc-dag"><b>' + esc(dag || "—") + "</b><span>" + esc(uur) + "</span></div>" +
      '<div class="btc-soort">' + esc(SOORT[x.soort] || x.soort) + '</div><div class="btc-tt">' + (x.thuis ? '<img src="../app/logo-btc.jpg" alt="Thuis op BTC">' : "") + esc(x.titel) + "</div>" +
      (x.detail ? '<div class="btc-dt">' + esc(x.detail) + "</div>" : "") + (x.actie ? '<span class="btc-actie">' + esc(x.actie) + "</span>" : "") + "</a>";
  }
  function laadWeek() {
    var tok = lees(SLEUTEL), noot = document.getElementById("btcWeekNoot");
    fetch(API + "club_mijn_week", { method: "POST", headers: { apikey: KEY, Authorization: "Bearer " + KEY, "Content-Type": "application/json" }, body: JSON.stringify({ p_token: tok, p_dagen: dagen() }) })
      .then(function (r) { return r.json(); })
      .then(function (r) {
        if (!r || r.fout || !r.items) { noot.textContent = "Niet beschikbaar."; return; }
        var te = r.items.filter(function (x) { return x.actie; }), plan = r.items.filter(function (x) { return !x.actie; });
        document.getElementById("btcWeekTeLijst").innerHTML = te.map(wk).join(""); document.getElementById("btcWeekTe").hidden = !te.length;
        document.getElementById("btcWeekPlanLijst").innerHTML = plan.map(wk).join(""); document.getElementById("btcWeekPlan").hidden = !plan.length;
        noot.hidden = r.items.length > 0; noot.textContent = "Niets gepland in deze periode en geen openstaande acties.";
      })
      .catch(function () { noot.textContent = "De server antwoordt niet."; });
  }
  function stijl() {
    var css = ":root{--btc-groen:#435B28;--btc-op-groen:#FFFFFF}" +
      "@media (prefers-color-scheme:dark){:root:not([data-theme=\"light\"]){--btc-groen:#C5E75A;--btc-op-groen:#152B46}}" +
      ":root[data-theme=\"dark\"]{--btc-groen:#C5E75A;--btc-op-groen:#152B46}" +
      ".btc-zij{display:none}.btc-raster,.btc-inhoud{display:contents}" +
      "@media (min-width:1024px){" +
      "body.btc-indeling>.wrap,body.btc-indeling header>.wrap,body.btc-indeling main>.wrap{max-width:1600px!important}" +
      "body.btc-indeling .btc-raster{display:grid;grid-template-columns:minmax(300px,360px) minmax(0,1fr);gap:28px;align-items:start}" +
      "body.btc-indeling .btc-inhoud{min-width:0;display:flex;flex-direction:column;gap:18px}" +
      ".btc-zij{display:flex;flex-direction:column;gap:16px;min-width:0;font-family:Montserrat,system-ui,sans-serif}}" +
      ".btc-kaart{background:var(--surface);border:1px solid var(--line);border-top:4px solid var(--lime,#C5E75A);border-radius:12px;padding:14px 16px;display:grid;gap:10px;color:var(--ink,var(--fg))}" +
      ".btc-kop{display:flex;align-items:baseline;gap:10px;position:relative;padding-right:30px}" +
      ".btc-kop h2{margin:0;color:var(--ink,var(--fg));font:700 20px 'League Spartan','Arial Narrow',Arial,sans-serif;letter-spacing:.06em;text-transform:uppercase}" +
      ".btc-sub{font-size:13px;color:var(--muted)}" +
      ".btc-knop{position:absolute;right:0;top:0;width:28px;height:28px;display:inline-flex;align-items:center;justify-content:center;background:none;border:0;border-radius:6px;padding:0;color:var(--muted);cursor:pointer}" +
      ".btc-knop:hover{color:var(--ink,var(--fg));background:var(--band,var(--bg))}.btc-knop:focus-visible{outline:2px solid var(--btc-groen);outline-offset:1px}" +
      ".btc-knop svg{transition:transform .15s}.btc-kaart.dicht .btc-knop svg{transform:rotate(-90deg)}.btc-kaart.dicht .btc-body{display:none}" +
      ".btc-body{display:grid;gap:10px}.btc-noot{margin:0;font-size:14px;color:var(--muted)}" +
      ".btc-groep{margin:0 0 6px;font:700 13px 'League Spartan','Arial Narrow',Arial,sans-serif;letter-spacing:.1em;text-transform:uppercase;color:var(--muted)}" +
      ".btc-lijst{display:grid;gap:8px}" +
      "a.btc-wk{display:grid;grid-template-columns:3.4em 1fr;gap:2px 12px;align-items:center;text-decoration:none;color:var(--ink,var(--fg));border:1px solid var(--line);border-radius:8px;padding:9px 12px;background:var(--bg)}" +
      "a.btc-wk:hover,a.btc-wk:focus-visible{border-color:var(--btc-groen)}a.btc-wk.thuis{border-color:var(--btc-groen)}" +
      ".btc-dag{grid-row:1/span 3;text-align:center;line-height:1.1}.btc-dag b{display:block;font:800 13px 'League Spartan','Arial Narrow',Arial,sans-serif;letter-spacing:.06em;text-transform:uppercase;color:var(--btc-groen)}" +
      ".btc-dag span{font-size:13px;color:var(--muted);font-variant-numeric:tabular-nums}" +
      ".btc-soort{font-size:11px;font-weight:600;letter-spacing:.08em;text-transform:uppercase;color:var(--muted)}" +
      ".btc-tt{font-weight:600;font-size:15px;line-height:1.3}.btc-tt img{width:16px;height:23px;object-fit:contain;background:#fff;border-radius:3px;padding:1px;vertical-align:-5px;margin-right:6px}.btc-dt{font-size:13px;color:var(--muted)}" +
      ".btc-actie{grid-column:2;justify-self:start;margin-top:4px;font:700 13px 'League Spartan','Arial Narrow',Arial,sans-serif;letter-spacing:.06em;text-transform:uppercase;background:var(--btc-groen);color:var(--btc-op-groen);border-radius:6px;padding:5px 10px}" +
      "@media (prefers-reduced-motion:reduce){.btc-knop svg{transition:none}}";
    var st = document.createElement("style"); st.textContent = css; document.head.appendChild(st);
  }
})();
