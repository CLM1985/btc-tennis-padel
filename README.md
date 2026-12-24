# BTC Wemmel – tennis & padel (GitHub Pages)

| Map | Pagina | Link |
|---|---|---|
| `/` | Mijn padel: startpagina met links naar alle clubpagina's | `https://clm1985.github.io/btc-tennis-padel/` |
| `ladder-inschrijving/` | Ladderinschrijving (`index.html`) en Mijn ladder (`app.html`) | `…/ladder-inschrijving/` |
| `beheer/` | Clublogin: codes, rollen, kapiteins, logboek (enkel beheerders) | `…/beheer/` |
| `klassementsimulator/` | Klassementsimulator (iedereen met een code; bereik volgens rol) | `…/klassementsimulator/` |
| `interclub/` | Interclub: kalender en uitslagen, ploeg inschrijven, mijn ploegen, overzicht voor commissie en bestuur | `…/interclub/` |
| `opstellingsplanner/` | Opstellingsplanner interclub (kapiteins, commissie, bestuur) | `…/opstellingsplanner/` |
| `spelerszoeker/` | Spelerszoeker: medespelers zoeken en meedoen met oproepen | `…/spelerszoeker/` |
| `whatsapp/` | WhatsApp-groepen per niveau, met toegangscontrole | `…/whatsapp/` |
| `interclubbijdrage/` | Simulator interclubbijdrage per ploeg (padelcommissie en bestuur) | `…/interclubbijdrage/` |
| `interclubplanning/` | Planning thuiswedstrijden interclub: aanvangsuren, Elit en te boeken terreinen (padelcommissie, bestuur kijkt mee) | `…/interclubplanning/` |
| `communicatie/` | Posts voor Canva: interclubdata als CSV voor Bulk Create (rol communicatie, commissie, bestuur) | `…/communicatie/` |

Geen enkele pagina bevat namen of gegevens: alles komt live uit Supabase `padel-interclub`
via publieke functies die zelf sessie en rol controleren. De publieke sleutel in de pagina's
geeft enkel toegang tot die functies; tabellen en schema's zijn afgeschermd.

## Clublogin (`beheer/`, schema `club`)
- Eén code per lid (6 tekens), gedeeld met Mijn ladder. Sessie 60 dagen; 5 foute codes = 15 min geblokkeerd.
- Rollen: commissie, bestuur, wedstrijdleider, beheerder (handmatig); kapitein automatisch uit de interclubploegen.
- Functies: `club_zoek`, `club_login`, `club_logout`, `club_mij`, `club_beheer_zoek`, `club_beheer_code`,
  `club_beheer_rol`, `club_beheer_kapiteins`, `club_beheer_koppel`, `club_beheer_logboek`.
- Vrijgegeven op 5/11/2026.

### Gebruik: wie telt mee (19/12/2026)
- Beheer → Gebruik: keuze **Iedereen / Zonder beheerders / Leden zonder rol** (standaard zonder beheerders). Geldt voor alle
  cijfers en de vergelijking met de vorige periode; niet voor het rapport per lid. Kapiteins blijven meetellen.
- "Leden met een account" telt accounts (e-mail en wachtwoord) én oude codes.
- `club_beheer_gebruik(p_token, p_van, p_tot, p_speler, p_filter)`. Script: `sql/01_Governance_Clublogin_gebruik_filter.sql`.

### Ledenlijst (19/12/2026)
- Beheer → tabblad **Ledenlijst** (`beheer/#ledenlijst`, enkel beheerders): alle leden met toegang tot de app (`club.v_lid`) met
  klassement padel, speelsterkte padel (padelstats, sinds 24/12/2026), tennis enkel en tennis dubbel, account ja/nee, rollen, kapitein en laatst actief. Zoeken, filteren, sorteren.
- Enkel lezen, geen export. Klik op een naam → Leden & codes voor dat lid.
- Functie `club_beheer_ledenlijst(p_token)`; menusleutel `beheer.ledenlijst`. Script: `sql/01_Governance_Clublogin_ledenlijst.sql`.

## Bekijk als rol (voorbeeldmodus, enkel beheerders)
- Startpagina, blok "Bekijk de app als…": lid, kapitein, trainer, hoofdcoach, commissie of bestuur. Daarna toont elke pagina
  een groene balk met "Voorbeeld stoppen".
- De rol hangt aan de sessie (`club.sessies.voorbeeld_rol`); `club.sessie()` maakt de transactie dan alleen-lezen en
  `club.heeft()` geeft voor de eigen speler enkel de voorbeeldrol(len). Aan/uit via `club_voorbeeld(p_token, p_rol)`, gelogd.
- Beperking: de kalender (Mijn padel, interclub) toont de eigen ploegen nog als kapitein als de beheerder ook kapitein is.
- Script: `sql/01_Governance_Clublogin_voorbeeldrol.sql`.

## Mijn padel (`/`) – één login
- De startpagina is de enige aanmeldpagina (`club_zoek`, `club_login`). Na aanmelden verschijnen de links volgens de rol
  (`club_mij.onderdelen`): opstellingsplanner enkel voor kapitein/commissie/bestuur, beheer enkel voor beheerders.
- Elke onderliggende pagina laadt eerst `toegang.js`: zonder (geldige) clubsessie → `../?terug=<pagina>`; na aanmelden
  terug naar die pagina (enkel pagina's van deze site). Afmelden op eender welke pagina meldt overal af.
- Mijn ladder vraagt met de clubsessie een laddersessie aan (`club_ladder_sessie`), zodat er geen tweede code nodig is.
  Zolang die functie niet bestaat, blijft de laddercode als reserve.
- Publiek (zonder login): enkel het inschrijvingsformulier `ladder-inschrijving/`.
- De beveiliging zit in de database (elke functie controleert de sessie); de pagina's zelf bevatten geen namen.

## Padellessen (`lessen/`)
- Voorstel 09_Leden_Groei (lessen), sectie 10; database: schema `club` (`les_momenten`, `les_inschrijvingen`, `les_piekuren`).
- **Leden**: groepsles (3) of individueel; enkel momenten op hun niveaus (klassement ±1 + rond de speelsterkte);
  inschrijven met akkoord over 50% voorschot; wachtlijst; max. 2 openstaande inschrijvingen; uitschrijven/afzeggen.
- **Trainers** (rol `trainer`): momenten 60/90 min, minstens 8 dagen en hoogstens 5 weken vooruit, wekelijks herhalen;
  controle op interclubthuiswedstrijden, tornooien op BTC en piekuren (max. 1 terrein, terrein 4); bericht voor Dominique
  (terrein in Elit), daarna "Terrein gereserveerd" → zichtbaar voor leden; bevestigen als volzet; betalingen manueel markeren.
- Functies: `club_les_data`, `club_les_inschrijven`, `club_les_uitschrijven`, `club_les_trainer`, `club_les_controle`,
  `club_les_voorstellen`, `club_les_terrein`, `club_les_bevestig`, `club_les_sluit`, `club_les_betaling`.

### Drie weergaven op één pagina (10/12/2026)
- **Padellessen** (menu Lessen, `lessen/`): enkel de tabbladen voor leden: Groepslessen, Privéles, Mijn lessen.
- **Lesgeven** (Clubwerking › Lessen, `lessen/#lesgeven`, rol trainer): Aanvragen, Lesmomenten, Agenda, Mijn beschikbaarheid.
- **Lessen opvolgen** (Clubwerking › Lessen, `lessen/#opvolgen`, rol hoofdcoach): Opvolging, Cijfers, Deelnemers, Financieel, Simulatie.
- Een tabblad rechtstreeks openen: `#lesgeven-agenda`, `#opvolgen-financieel`, … De oude links `#trainer` en `#overzicht`
  (meldingen, MyBTC) blijven werken. `#trainer` opent Aanvragen als er een nieuwe aanvraag wacht, anders de Agenda.
- De pagina meldt met `BTC.plaats()` (in `toegang.js`) dat Lesgeven en Lessen opvolgen bij de knop Clubwerking horen.
- Geen wijziging in de database of de rechten: de sleutels `lessen.trainer` en `lessen.overzicht` in de
  zichtbaarheidsmatrix blijven dezelfde. Enkel de namen in de matrix: `sql/01_Governance_Clublogin_menu_namen.sql` (optioneel).

### Goedkeuring, reeksen en gewenst aantal (10/12/2026)
- **Groepsles**: trainer stelt voor → status `aangevraagd` (Wacht op goedkeuring) → een hoofdcoach keurt goed of af (met reden) op
  Lessen opvolgen › Opvolging → status `voorgesteld` (Wacht op terrein) → trainer haalt in zijn agenda het bericht voor
  Dominique op en meldt "Terrein gereserveerd" → `open`. Een hoofdcoach mag zijn eigen voorstel goedkeuren. Privélessen: geen goedkeuring.
- **5 weken**: enkel de eerste les van een reeks moet binnen 5 weken vallen; de volgende hoogstens 4 weken na de eerste.
- **Privéles**: het lid kan het gewenste aantal lessen opgeven (1–10, optioneel); de trainer ziet het bij de aanvraag.
- Functies: `club_les_goedkeuringen`, `club_les_goedkeur`, `club_les_bericht`; `club_les_aanvraag` kreeg `p_aantal`.
- Database: `sql/01_Governance_Clublogin_lessen_goedkeuring.sql` (eerst uitvoeren, dan pas de pagina publiceren);
  test zonder gevolgen: `sql/01_Governance_Clublogin_lessen_goedkeuring_test.sql`.

## Clubwerking in domeinen (10/12/2026)
- Volgorde: Interclub, Tornooien, Ladder, Lessen, Commissie, Communicatie, Beheer. Een domein zonder zichtbare pagina
  verschijnt niet. Interclub bevat Planning thuiswedstrijden en Tornooien bevat Vrijwilligers (15/12/2026); Ladder heeft nog geen beheerpagina.
- De indeling staat op twee plaatsen die gelijk moeten blijven: `GROEPEN` in `toegang.js` (veld `dom`, hoofdmenu op
  elke onderliggende pagina) en het blok `#clubwerking` in `index.html` (startpagina).
- Beheer heeft drie tegels: Leden en rollen (`beheer/`), Zichtbaarheid (`beheer/#zichtbaarheid`), Gebruik (`beheer/#gebruik`).

## Planning thuiswedstrijden (`interclubplanning/`, 15/12/2026)
- Clubwerking › Interclub. Per speelweekend alle thuisontmoetingen padel op een tijdlijn per dag met twee terreinblokken
  (terrein 1–2 en 3–4, 2u30 per ontmoeting). Verslepen naar een ander uur of blok = voorlopige planning; het groene vak
  toont het venster waarbinnen de thuisploeg zelf mag kiezen. "Stel oplossing voor" zoekt de kleinste verschuiving zonder overlap.
- Stappen: voorlopig → afgevinkt als ingevoerd in Elit → bevestigd zodra de scraper hetzelfde uur bij Tennis Vlaanderen ophaalt.
  Toont TV een ander uur dan gepland: **afwijking**. TV wint, de ontmoeting staat op het uur van TV; zonder overlap kan de
  commissie dat uur bevestigen (de afwijking blijft zichtbaar), anders corrigeren in Elit of herplannen.
- Onderaan: "Terreinen te boeken" (van–tot per terreinblok, met kopieerknop) en het reservatierooster per terrein en half uur.
  Boeking begint op de slotgrens van het terrein vóór of op het aanvangsuur en eindigt met minstens 30 min marge op de volgende
  slotgrens (weekdag: tot sluiting).
- Toegang: commissie en beheerder plannen; bestuur kijkt mee (menu `interclub.thuisplanning`, voor bestuur aan te zetten in
  Beheer › Zichtbaarheid). Volle breedte, zonder MyBTC en Clubkalender (`data-zonder-zijbalk`).
- Database: `sql/03_Competitie_Interclub_thuisplanning.sql` (tabellen `club.icp_*`, view `club.v_icp`, functies `club_icp_data`,
  `club_icp_zet`, `club_icp_elit`, `club_icp_bevestig`, `club_icp_test`). Vensters, slots, duur en marge staan in
  `club.icp_instellingen`; de deadline voor Elit per periode in `club.icp_periodes`. Het standaarduur is het eerste uur dat de
  pagina van TV zag (open de pagina dus kort na de loting). Geen wijziging aan de scraper.
- **Testperiode Najaar 2026** (`club.icp_periodes.test`): echte thuisontmoetingen op de standaarduren per reeks, met knoppen
  om de gespeelde uren te laden, terug te zetten en de ophaling bij TV na te bootsen (ook met een ingavefout). Verbergen na
  akkoord: `update club.icp_periodes set zichtbaar = false where periode_id = 117;`

## Vrijwilligers tornooien (`vrijwilligers/`, 15/12/2026)
- Shiftplanning voor de eigen tornooien: wie helpt wanneer als wedstrijdleider, aan het onthaal (ballen, uitslagen)
  of bij de prijsuitreiking. SQL: `sql/04_Tornooien_Vrijwilligers.sql` (tabellen `club.vrw_*`, functies `club_vrw_*`).
- Toegang: rol **vrijwilliger** (nieuw, enkel toe te kennen door een beheerder), commissie en beheerder.
  Menu `vrijwilligers` start niet vrijgegeven: zet het open in Beheer › Zichtbaarheid zodra de planning klaar is.
- Lay-out volgens de mock-up "MyBTC – Vrijwilligersplanning". Drie tabbladen: Planning (één tornooi tegelijk, per dag
  een kaart per shift, filter "Enkel open", klik → shiftdetail met inschrijven), Mijn shifts, Beheer (commissie en
  beheerder: kerncijfers, weekchips, raster dag × taak; klik op een vak om toe te wijzen of te verwijderen; Export CSV;
  shifts toevoegen, aanpassen, schrappen; wedstrijdleider per tornooi). Rasterkolommen = tijdsblokken van de taak met de
  meeste shifts die dag; een langere shift loopt over meerdere kolommen.
- Regels in de database: enkel leden; wedstrijdleider-shifts enkel met de rol wedstrijdleider; geen dubbele of
  overlappende shifts. Een volle shift blijft zichtbaar als volzet, maar extra mensen kunnen zich toch inschrijven (bv. met 2). Uitschrijven kan tot 7 dagen voor de shift, daarna enkel
  "vervanging vragen". Uitschrijven en vervanging vragen geven een melding aan alle beheerders en de wedstrijdleider
  van dat tornooi; toewijzen, weghalen en schrappen een melding aan het lid. Alles komt in het logboek.
- Eigen shifts staan in MyBTC (`club_mijn_week`, soort `vrijwilliger`) en in de agendafeed (`club.agenda_ics`).
  Commissie en beheerders zien in MyBTC ook de open shifts en de gevraagde vervangingen.
- Geen gedeelde planning met KOTK. Startgegevens 2027: 6 tornooien (W13, W17, W18, W22, W24, weektornooi KOTK
  16–22/8) en 51 shifts, wedstrijdleider standaard Chris Meert (aan te passen in Beheer).

## Tornooien (`tornooien/`)
- Lijst van alle interne BTC-padeltornooien (`club_tornooien_lijst`) voor wie aangemeld is: naam, datum, aantal reeksen.
- Detail per tornooi in de lay-out van het tornooirapport (poules, berekende stand, volledige bracket, overzicht reeksen).
  Het model wordt in de pagina opgebouwd uit de ruwe rijen van `club_tornooi_rapport`, met dezelfde rekenregels als
  `scraper/tornooi_rapport.py` (pariteit getest op W21 en Padelladder-finaleweekend).
- Toegang tot de details: iedereen die aangemeld is, alle tornooien (B2 aangepast op 5/11/2026).
  Jeugdreeksen worden niet doorgegeven.
- Links per tornooi en reeks: `tornooien/#t<tornooi-ID>-<reeks>`.

## Ladder – inschrijving (`ladder-inschrijving/`)

Inschrijvingsformulier voor de padelladder van BTC Wemmel (Ladderreglement v1.2).
Eén HTML-pagina op GitHub Pages; bevat geen namen of gegevens. Alles komt live uit Supabase
(`padel-interclub`, schema `ladder`) via drie publieke functies:

| Functie | Doel |
|---|---|
| `ladder_config()` | open seizoen en ladders, aantal ploegen (geen persoonsgegevens) |
| `ladder_zoek_lid(ladder, zoekterm, partner_van)` | max. 10 leden van het ledenjaar vanaf 3 letters, met toelating voor die ladder |
| `ladder_inschrijven(ladder, inschrijver, partner, email, website, gsm, gsm_delen, email_delen)` | enkel invoegen: ploeg als `aangemeld`, mailadres voor de inlogcode, gsm en contactkeuze (minstens één kanaal delen) |

Regels in de database: enkel leden van het ledenjaar · dames: enkel speelsters · gemengd: één speler en één speelster ·
niet twee keer in dezelfde ladder · maximaal 2 ladders per speler.

- Simulatie (niets opgeslagen): `?simulatie=1`
- De publieke sleutel in `index.html` en `app.html` geeft enkel toegang tot de publieke ladderfuncties hieronder en hierboven; de tabellen zelf zijn afgeschermd.

### Mijn ladder (`ladder-inschrijving/app.html`)

Schermen na aanmelding (naam zoeken + persoonlijke code van 6 tekens; 5 foute pogingen = 15 minuten geblokkeerd).
Sessie van 60 dagen, enkel als willekeurig token in de browser (de database bewaart enkel de hash).

| Scherm | Functies in Supabase |
|---|---|
| Aanmelden / code aanvragen | `ladder_zoek_deelnemer`, `ladder_login`, `ladder_logout`, `ladder_code_aanvragen` |
| Mijn ploegen: wedstrijd plannen, bevestigen, uitslag, bevestigen/betwisten, weer, forfait | `ladder_mijn`, `ladder_plan`, `ladder_plan_bevestig`, `ladder_uitslag`, `ladder_bevestig`, `ladder_weer`, `ladder_forfait` |
| Agenda 0/1/2 per ronde | `ladder_agenda` |
| Stand (gespeeld, gewonnen, ▲/▼ t.o.v. vorige ronde, 🔥 bij 3+ overwinningen op rij, 💪 meeste wedstrijden, bij gelijkstand meeste overwinningen) + ratingverloop (lijngrafiek per ploeg over de rondes) | `ladder_stand`, `ladder_ratingverloop` |
| Wedstrijden: alle ladders of één ladder, per ronde, met uitslag, ratingwijziging en wissel | `ladder_wedstrijden` |
| Contact: gsm en e-mail delen (opt-in), WhatsApp- en mailknop naar tegenstanders van een lopende wedstrijd | `ladder_contact`, `ladder_mijn` |
| Partner wijzigen (15 %-regel) | `ladder_zoek_partner`, `ladder_partner` |

Privacy: `ladder_mijn` registreert enkel de actieve dag per speler (opvolging ladder, gewist na het seizoen). Gsm-nummers en e-mailadressen worden enkel gedeeld na toestemming (opt-in) en zijn enkel zichtbaar voor de tegenstanders van een lopende wedstrijd.

## Opstellingsplanner (`opstellingsplanner/`, fase 3)
- Zelfde login. Gegevens live via `club_planner_data` (ploegen, wedstrijden, poule, spelerslijsten met speelsterkte).
- Kapitein: enkel eigen ploeg(en), mag plannen · commissie: alle ploegen, mag plannen · bestuur: alle ploegen, inzage.
- Plannen in `club.opstellingen` via `club_planner_plan` / `club_planner_bewaar` met versiecontrole:
  wie op een verouderde versie bewaart, krijgt de nieuwste versie terug in plaats van te overschrijven.

## Klassementsimulator (`klassementsimulator/`)
- Zelfde login. Gegevens via `club_simulator_data` (zelfde inhoud als `simulator_bulk`, gefilterd per rol):
  commissie alle interclubspelers 2026 · kapitein zichzelf + ploegspelers · anderen enkel zichzelf.
- Tegenstanders enkel met klassement, zonder namen.

## Interclub (`interclub/`)
- Achter de clublogin. Script: `03_Competitie_Interclubinschrijving_app.sql` (padelcommissie-project).
- **Kalender**: komende padelinterclubwedstrijden van alle BTC-ploegen en uitslagen van de voorbije 3 weken; filter "Mijn ploegen"; per wedstrijd een agenda-bestand (.ics).
- **Inschrijven**: zelfde controles als het publieke formulier (`btc-padel-inschrijving`), maar de kapitein is altijd het aangemelde lid en de ledenzoeker werkt enkel met sessie. Teamgenoten met meldingen aan krijgen een pushmelding.
- **Overzicht** (commissie, bestuur): alle inschrijvingen (app en publiek formulier), status, betaalstatus en interne notitie zetten (gelogd), CSV-export.
- Functies: `club_ic_data`, `club_ic_zoek_lid`, `club_ic_inschrijven`, `club_ic_kalender`, `club_ic_overzicht`, `club_ic_status`; `club_mij.onderdelen.interclub`.
- De link op de startpagina verschijnt pas na het uitvoeren van het SQL-script (`club_mij` met `interclub`).

## Gebruik van de app (`beheer/` → tabblad Gebruik, enkel beheerders)
- Doel: opvolgen hoe de app gebruikt wordt (geen beveiligingslogboek).
- `toegang.js` meldt elk paginabezoek en de eerste klik op elk tabblad via `club_bezoek(p_token, p_pagina, p_onderdeel, p_apparaat)`;
  `club_login` telt gelukte aanmeldingen. Niet in de voorbeeldmodus.
- Opslag `club.gebruik`: per dag, lid, pagina, tabblad en gsm/computer één teller. Geen IP, geen uur, geen inhoud. Na 12 maanden gewist.
- Rapport `club_beheer_gebruik(p_token, p_van, p_tot)`: kerncijfers met vergelijking tegenover de vorige periode, actieve leden per dag,
  meest gebruikte pagina's en tabbladen, weekdag, gsm/computer, bereik per rol, leden en niet-actieve leden.
- Per lid: klik op een naam in de ledenlijst → hetzelfde rapport voor dat lid (`p_speler`); Esc of "Alle leden" wist de filter.
- Scripts: `sql/01_Governance_Clublogin_gebruik.sql` (volledig) en `sql/01_Governance_Clublogin_gebruik_lid.sql` (enkel de uitbreiding per lid).

## Interclubbijdrage (`interclubbijdrage/`)
- Simulator voor de interclubbijdrage per ploeg (nota BTC-PC-MM004): bijdrage, ballen, catering, trainingen, extra en
  een teamles voor ploegen met 2 thuismatchen. Toont saldo per jaar, break-even, saldo per seizoen en of elke ploeg evenveel terugkrijgt.
- Link onder **Padelcommissie** op de startpagina. Gegevens via `club_ic_bijdrage_data(p_token)`: enkel aantallen per seizoen
  (ploegen met 2/3 thuismatchen, poule- en eindrondethuismatchen) en de groepstarieven uit Lessen; toegang commissie en bestuur.
- Script: `sql/03_Competitie_Interclubbijdrage_simulator.sql`. Instellingen worden per toestel bewaard (`btc-ic-bijdrage`).
- Volle breedte zonder MyBTC/Clubkalender: `window.BTC_GEEN_ZIJBALK=1` vóór `toegang.js` (werkt voor elke pagina).

## Spelerszoeker (`spelerszoeker/`)
- Leden plaatsen een oproep (moment, terreinstatus, aantal heren/dames/vrij samen 1–3, optioneel niveaubereik, opmerking).
- Niveau belangrijk: leden met een klassement buiten het bereik zien de oproep niet en krijgen geen melding. Enkel klassement, geen speelsterkte.
- Wie eerst komt, speelt mee; max. 3 lopende oproepen per lid; "gereserveerd" kan pas binnen 7 dagen (venster Elit).
- Volledige naam en klassement zichtbaar voor aangemelde leden. Meldingen via `club.meldingen`; melding bij nieuwe oproepen is opt-in.
- Functies: `club_zoeker`, `club_zoeker_plaats`, `club_zoeker_doe_mee`, `club_zoeker_afmelden`, `club_zoeker_annuleer`,
  `club_zoeker_terrein`, `club_zoeker_meldingen`. Script: `sql/01_Governance_Clublogin_spelerszoeker.sql`.
- **WhatsApp-groepen per niveau** (`whatsapp/`): knop op de startpagina (Samen spelen, onder Spelerszoeker). De pagina toont alle groepen;
  groepen waar het lid niet in mag staan in grijswaarden en tonen bij een tik waarom. Toegang: eigen niveau + de groep net daaronder;
  hogere speelsterkte telt mee; hoogste groep open voor alle hogere niveaus. De uitnodigingslink komt pas bij een klik uit de database
  (`club_wa_link`, gelogd). Links instellen: Beheer → WhatsApp-groepen (`club_wa_beheer`). Script: `sql/01_Governance_Clublogin_whatsapp.sql`.

## Posts voor Canva (`communicatie/`)
- Voor de communicatieverantwoordelijke (rol `communicatie`, toe te kennen in `beheer/`), commissie en bestuur.
- Periode kiezen (komend weekend, deze/volgende week, vorig weekend of vrij), vooruitblik of uitslagen, één post per dag of week,
  max. aantal wedstrijden per post (= kaarten in het Canva-sjabloon). Download één CSV per aantal wedstrijden voor Canva Bulk Create.
- Kolommen per post: titel, periode, deel, aantal; per wedstrijd n: ploeg, thuis_uit, tegenstander, regel, ronde, uur, dag, kapitein, uitslag, resultaat.
- Kapiteinsnamen van BTC mogen in de communicatie (beslissing 9/11/2026). Geen namen van tegenstanders.
- Nette clubnamen van tegenstanders: standaardregel + vertaaltabel `club.comm_clubnamen`, aan te passen op de pagina (gelogd).
- Functies: `club_comm_post`, `club_comm_clubnaam`. Script: `sql/05_Evenementen_Communicatie_canva.sql`.
