-- 01_Governance – Clublogin: zelf registreren op naam (QR-code of link) + lidjaar met harde grens op 1/4
-- Versie 2 · voorbereid 7/12/2026 (vervangt de niet-uitgevoerde versie van 22/11). NOG NIET UITGEVOERD.
--
-- Beslissingen CLM 7/12/2026
--  * Laagdrempelig: QR-code of link → naam typen → (bij dubbele naam: geboortejaar) → e-mail + wachtwoord → meteen actief.
--    Geen goedkeuring vooraf; misbruik wordt in een sportclub niet verwacht. Vergissingen: knop "Dit ben ik / naam al in gebruik".
--  * Toegang (beslist 14/12/2026): leden van het lopende lidjaar; vanaf 1/1 ook al de leden van het volgende lidjaar.
--    Lidmaatschap loopt tot 31/3; daarna nog één maand toegang (tot 30/4). Vanaf 1/5 gaat wie niet hernieuwde naar het archief.
--    Nu (dec 2026) enkel 2026; 1/1–30/4/2027: 2026 en 2027; vanaf 1/5/2027 enkel 2027.
--  * Archief: account blijft bewaard maar kan niet aanmelden. Bij hernieuwing werkt het vanzelf weer.
--    De beheerder kan een lid uit het archief tijdelijk terug openzetten tot een gekozen datum (club.toegang_uitzonderingen).
--    Definitief wissen: enkel als de beheerder een bewaartermijn instelt (standaard geen) en "Archief opruimen" gebruikt.
--  * Lijst niet laten leeglopen: enkel exacte naam (volgorde, hoofdletters en accenten maken niet uit), geen suggesties,
--    geen lidnummer of klassement in het antwoord, begrenzing per IP-adres.
--
-- Bestaande login (naam + code via club_login) blijft ongewijzigd werken.
-- Patroon: tabellen dicht (RLS zonder policies), alles via security-definer-functies, logboek, bcrypt/SHA-256.

-- ------------------------------------------------------------------ 1. lidjaar: harde grens op 1 april
-- Lidjaar loopt van 1/4 tot 31/3. Tot en met 31/3/2027 is het lidjaar 2026; vanaf 1/4/2027 is het 2027.
create or replace function club.huidig_lidjaar() returns int
language sql stable set search_path = '' as $$
  select extract(year from ((now() at time zone 'Europe/Brussels')::date - interval '3 months'))::int
$$;

-- Oudste lidjaar dat nog toegang geeft: het lopende lidjaar, verlengd met één maand (tot 30/4).
create or replace function club.toegang_vanaf_jaar() returns int
language sql stable set search_path = '' as $$
  select extract(year from ((now() at time zone 'Europe/Brussels')::date - interval '4 months'))::int
$$;

-- Uitzonderingen: leden uit het archief die de beheerder tijdelijk terug toegang geeft
create table if not exists club.toegang_uitzonderingen (
  speler_id int primary key,
  tot date not null,
  reden text,
  door int not null,
  aangemaakt timestamptz not null default now()
);
alter table club.toegang_uitzonderingen enable row level security;
revoke all on club.toegang_uitzonderingen from public, anon, authenticated;

-- Lid met toegang:
--   * lid van het lopende lidjaar (met één maand speling tot 30/4);
--   * vanaf 1 januari ook lid van het volgende lidjaar (vroege hernieuwing);
--   * of een uitzondering van de beheerder die nog loopt.
--   dec 2026: 2026 · 1/1–30/4/2027: 2026 en 2027 · vanaf 1/5/2027: 2027 · vanaf 1/1/2028: 2027 en 2028
-- Was: de laatste twee jaren in de ledenlijst (daardoor kwamen leden van 2025 nog binnen).
-- Geldt meteen voor alle pagina's en sessies (club.sessie gebruikt deze view).
create or replace view club.v_lid as
  select distinct on (l.speler_id) l.speler_id, l.naam, l.geslacht, l.padel, l.jaar
    from public.leden l
   -- grenzen als subselect: één keer berekend i.p.v. per rij (anders 9 s voor club_mij, 14/12/2026)
   where l.jaar between (select extract(year from ((now() at time zone 'Europe/Brussels')::date - interval '4 months'))::int)
                    and (select extract(year from (now() at time zone 'Europe/Brussels'))::int)
      or l.speler_id in (select u.speler_id from club.toegang_uitzonderingen u
                          where u.tot >= (now() at time zone 'Europe/Brussels')::date)
   order by l.speler_id, l.jaar desc;

-- ------------------------------------------------------------------ 2. tabellen
-- Lidnummer en geboortejaar van Tennis Vlaanderen (later via de scraper; nu manueel via beheer voor dubbele namen)
create table if not exists club.lid_gegevens (
  speler_id int primary key,              -- = userId op de site van Tennis Vlaanderen
  lidnummer int,                          -- lidnummer zoals getoond op het profiel van Tennis Vlaanderen
  geboortejaar int check (geboortejaar between 1900 and 2100),
  bron text not null default 'beheer',    -- 'beheer' | 'scraper'
  bijgewerkt timestamptz not null default now()
);

create table if not exists club.accounts (
  speler_id int primary key,
  email text not null,                    -- kleine letters
  wachtwoord_hash text not null,          -- bcrypt
  herkomst text not null,                 -- 'registratie' | 'profiel' | 'link'
  aangemaakt timestamptz not null default now(),
  mislukte_pogingen int not null default 0,
  geblokkeerd_tot timestamptz
);
create index if not exists accounts_email on club.accounts (email);

-- Kortlevende sleutels: na het zoeken (registratie) of bij een keuze tussen gezinsleden (aanmelden)
create table if not exists club.registratie_sleutels (
  token_hash text primary key,
  soort text not null check (soort in ('registratie','login')),
  speler_ids int[] not null,
  aangemaakt timestamptz not null default now(),
  verloopt timestamptz not null
);

-- Begrenzing per IP-adres (enkel een hash, geen IP-adres bewaard; gewist na 1 dag)
create table if not exists club.zoek_pogingen (
  id bigserial primary key,
  ip_hash text not null,
  moment timestamptz not null default now()
);
create index if not exists zoek_pogingen_ip on club.zoek_pogingen (ip_hash, moment);

-- Meldingen voor de beheerder ("dit ben ik", dubbele naam niet op te lossen, te jong …)
create table if not exists club.registratie_meldingen (
  id bigserial primary key,
  soort text not null,                    -- 'naam in gebruik' | 'dubbele naam' | 'leeftijd'
  speler_ids int[] not null,
  email text,
  bericht text,
  aangemaakt timestamptz not null default now(),
  afgehandeld_door int,
  afgehandeld_op timestamptz
);

-- Eenmalige links om een (nieuw) wachtwoord te kiezen (gemaakt door de beheerder)
create table if not exists club.wachtwoord_links (
  token_hash text primary key,
  speler_id int not null,
  gemaakt_door int not null,
  aangemaakt timestamptz not null default now(),
  verloopt timestamptz not null,
  gebruikt_op timestamptz
);

create table if not exists club.registratie_instelling (
  id int primary key default 1 check (id = 1),
  open boolean not null default true,
  min_leeftijd int,                       -- null = geen grens (beslist 14/12/2026); enkel als het geboortejaar gekend is
  archief_bewaren_maanden int,            -- null = archief niet wissen (standaard); anders: accounts wissen na zoveel maanden in het archief
  gewijzigd_door int,
  gewijzigd_op timestamptz
);
insert into club.registratie_instelling (id) values (1) on conflict do nothing;
alter table club.registratie_instelling add column if not exists archief_bewaren_maanden int;

do $$ declare t text; begin
  foreach t in array array['lid_gegevens','accounts','registratie_sleutels','zoek_pogingen','registratie_meldingen',
                           'wachtwoord_links','registratie_instelling'] loop
    execute format('alter table club.%I enable row level security', t);
    execute format('revoke all on club.%I from public, anon, authenticated', t);
  end loop;
end $$;
revoke all on sequence club.zoek_pogingen_id_seq, club.registratie_meldingen_id_seq from public, anon, authenticated;

-- Sessies en agendalinks hingen via een foreign key aan club.toegang (de code-login). Leden die zich registreren
-- hebben geen code, dus die koppeling moet weg (gevonden bij de test van 14/12/2026). Wie een account intrekt,
-- beëindigt de sessies zelf (club_beheer_account_intrekken).
alter table club.sessies drop constraint if exists sessies_speler_id_fkey;
alter table club.agenda drop constraint if exists agenda_speler_id_fkey;

-- ------------------------------------------------------------------ 3. hulpfuncties (niet publiek)
create or replace function club.email_norm(p text) returns text
language sql immutable set search_path = '' as $$ select nullif(lower(btrim(coalesce(p,''))), '') $$;

create or replace function club.email_geldig(p text) returns boolean
language sql immutable set search_path = '' as $$ select coalesce(p ~ '^[^@\s]+@[^@\s]+\.[a-z]{2,}$', false) $$;

-- Naam als gesorteerde woorden: "Wout Janssens" = "Janssens Wout" = "JANSSENS, wout"
create or replace function club.naam_sleutel(p text) returns text
language sql immutable set search_path = '' as $$
  select coalesce(string_agg(w, ' ' order by w), '')
    from unnest(string_to_array(btrim(regexp_replace(regexp_replace(inschrijvingen.normaliseer(p), '[^a-z0-9]+', ' ', 'g'), '\s+', ' ', 'g')), ' ')) w
   where w <> ''
$$;

-- Hash van het IP-adres van de aanvrager (PostgREST geeft de headers mee)
create or replace function club.aanvrager() returns text
language sql stable set search_path = '' as $$
  select encode(extensions.digest('btc-ip|' || coalesce(
           nullif(btrim(split_part(coalesce(
             (current_setting('request.headers', true)::json ->> 'cf-connecting-ip'),
             (current_setting('request.headers', true)::json ->> 'x-real-ip'),
             (current_setting('request.headers', true)::json ->> 'x-forwarded-for'), ''), ',', 1)), ''),
           'onbekend'), 'sha256'), 'hex')
$$;

-- true = te veel pogingen. Per IP max. 20 per 10 minuten; in totaal max. 600 per uur.
create or replace function club.te_veel_pogingen() returns boolean
language plpgsql security definer set search_path = '' as $$
declare v_ip text := club.aanvrager();
begin
  delete from club.zoek_pogingen where moment < now() - interval '1 day';
  if (select count(*) from club.zoek_pogingen where ip_hash = v_ip and moment > now() - interval '10 minutes') >= 20
     or (select count(*) from club.zoek_pogingen where moment > now() - interval '1 hour') >= 600 then
    return true;
  end if;
  insert into club.zoek_pogingen (ip_hash) values (v_ip);
  return false;
end $$;

create or replace function club.maak_sleutel(p_soort text, p_ids int[], p_minuten int) returns text
language plpgsql security definer set search_path = '' as $$
declare v text := encode(extensions.gen_random_bytes(24),'hex');
begin
  delete from club.registratie_sleutels where verloopt < now();
  insert into club.registratie_sleutels (token_hash, soort, speler_ids, verloopt)
  values (encode(extensions.digest(v,'sha256'),'hex'), p_soort, p_ids, now() + make_interval(mins => p_minuten));
  return v;
end $$;

create or replace function club.lees_sleutel(p_soort text, p_sleutel text) returns int[]
language sql stable security definer set search_path = '' as $$
  select speler_ids from club.registratie_sleutels
   where token_hash = encode(extensions.digest(coalesce(p_sleutel,''),'sha256'),'hex')
     and soort = p_soort and verloopt > now()
$$;

-- Nieuwe sessie (zelfde werking als club_login) en aanmelding tellen
create or replace function club.maak_sessie(p_speler int) returns text
language plpgsql security definer set search_path = '' as $$
declare v_token text := encode(extensions.gen_random_bytes(32),'hex');
begin
  delete from club.sessies where verloopt < now();
  insert into club.sessies (token_hash, speler_id, verloopt)
  values (encode(extensions.digest(v_token,'sha256'),'hex'), p_speler, now() + interval '60 days');
  insert into club.gebruik (dag, speler_id, pagina)
  values ((now() at time zone 'Europe/Brussels')::date, p_speler, 'aanmelding')
  on conflict (dag, speler_id, pagina, onderdeel, apparaat)
  do update set aantal = club.gebruik.aantal + 1, laatste = now();
  return v_token;
end $$;

revoke all on function club.email_norm(text), club.email_geldig(text), club.naam_sleutel(text), club.aanvrager(),
  club.te_veel_pogingen(), club.maak_sleutel(text,int[],int), club.lees_sleutel(text,text), club.maak_sessie(int)
  from public, anon, authenticated;

-- ------------------------------------------------------------------ 4. publiek: registreren
-- Stap 1: naam zoeken. Enkel een exacte naam; antwoord zonder lidnummer of klassement.
-- status: 'gevonden' (sleutel, naam) | 'dubbel' (sleutel, naam; vraag het geboortejaar) | 'in_gebruik' (sleutel)
--         | 'niet_gevonden' | fout
create or replace function public.club_registratie_zoek(p_naam text, p_website text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_ids int[]; v_naam text; v_sleutel text := club.naam_sleutel(p_naam);
begin
  if coalesce(p_website,'') <> '' then return jsonb_build_object('status','niet_gevonden'); end if;   -- honeypot
  if not (select open from club.registratie_instelling where id = 1) then
    return jsonb_build_object('fout','registreren is tijdelijk gesloten');
  end if;
  if club.te_veel_pogingen() then return jsonb_build_object('fout','te veel pogingen; probeer het over 10 minuten opnieuw'); end if;
  if position(' ' in v_sleutel) = 0 then                       -- minstens twee woorden
    return jsonb_build_object('fout','vul je voornaam en familienaam in');
  end if;
  select array_agg(speler_id order by speler_id), min(naam) into v_ids, v_naam
    from club.v_lid where club.naam_sleutel(naam) = v_sleutel;
  if v_ids is null then return jsonb_build_object('status','niet_gevonden'); end if;
  if array_length(v_ids, 1) > 1 then
    return jsonb_build_object('status','dubbel','naam', v_naam, 'sleutel', club.maak_sleutel('registratie', v_ids, 30));
  end if;
  if exists (select 1 from club.accounts where speler_id = v_ids[1]) then
    return jsonb_build_object('status','in_gebruik','naam', v_naam, 'sleutel', club.maak_sleutel('registratie', v_ids, 30));
  end if;
  return jsonb_build_object('status','gevonden','naam', v_naam, 'sleutel', club.maak_sleutel('registratie', v_ids, 30));
end $$;

-- Stap 2: e-mail en wachtwoord. Bij een dubbele naam ook het geboortejaar.
-- status: 'actief' (token) | 'in_gebruik' | 'nagekeken' (gaat naar de beheerder) | fout
create or replace function public.club_registreer(p_sleutel text, p_email text, p_wachtwoord text,
  p_geboortejaar int default null, p_website text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_ids int[] := club.lees_sleutel('registratie', p_sleutel); v_id int; v_email text := club.email_norm(p_email);
        v_gb int; v_min int; n int;
begin
  if coalesce(p_website,'') <> '' then return jsonb_build_object('fout','aanvraag geweigerd'); end if;
  if v_ids is null then return jsonb_build_object('fout','je sessie is verlopen; zoek je naam opnieuw'); end if;
  if not club.email_geldig(v_email) then return jsonb_build_object('fout','geen geldig e-mailadres'); end if;
  if length(coalesce(p_wachtwoord,'')) < 10 then return jsonb_build_object('fout','het wachtwoord moet minstens 10 tekens hebben'); end if;

  if array_length(v_ids, 1) = 1 then
    v_id := v_ids[1];
  else
    if p_geboortejaar is null then return jsonb_build_object('fout','vul je geboortejaar in'); end if;
    select count(*), min(g.speler_id) into n, v_id
      from club.lid_gegevens g where g.speler_id = any(v_ids) and g.geboortejaar = p_geboortejaar;
    if n <> 1 then
      insert into club.registratie_meldingen (soort, speler_ids, email, bericht)
      values ('dubbele naam', v_ids, v_email, 'opgegeven geboortejaar ' || p_geboortejaar);
      delete from club.registratie_sleutels where token_hash = encode(extensions.digest(p_sleutel,'sha256'),'hex');
      return jsonb_build_object('status','nagekeken');
    end if;
  end if;

  if not exists (select 1 from club.v_lid where speler_id = v_id) then
    return jsonb_build_object('fout','je bent geen lid meer van BTC Wemmel');
  end if;
  if exists (select 1 from club.accounts where speler_id = v_id) then
    return jsonb_build_object('status','in_gebruik');
  end if;

  -- leeftijdsgrens (enkel als ingesteld en het geboortejaar gekend is)
  select min_leeftijd into v_min from club.registratie_instelling where id = 1;
  select geboortejaar into v_gb from club.lid_gegevens where speler_id = v_id;
  if v_min is not null and v_gb is not null
     and extract(year from now() at time zone 'Europe/Brussels')::int - v_gb < v_min then
    insert into club.registratie_meldingen (soort, speler_ids, email, bericht)
    values ('leeftijd', array[v_id], v_email, 'jonger dan ' || v_min);
    return jsonb_build_object('status','nagekeken');
  end if;

  insert into club.accounts (speler_id, email, wachtwoord_hash, herkomst)
  values (v_id, v_email, extensions.crypt(p_wachtwoord, extensions.gen_salt('bf', 10)), 'registratie');
  delete from club.registratie_sleutels where token_hash = encode(extensions.digest(p_sleutel,'sha256'),'hex');
  insert into club.logboek (door, actie, speler_id, detail) values (v_id, 'geregistreerd', v_id, null);
  return jsonb_build_object('status','actief','token', club.maak_sessie(v_id));
end $$;

-- "Dit ben ik, maar ik heb geen account gemaakt" of "ik vind mezelf niet": melding voor de beheerder
create or replace function public.club_registratie_melden(p_sleutel text, p_email text, p_bericht text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_ids int[] := club.lees_sleutel('registratie', p_sleutel); v_email text := club.email_norm(p_email);
begin
  if v_ids is null then return jsonb_build_object('fout','je sessie is verlopen; zoek je naam opnieuw'); end if;
  if not club.email_geldig(v_email) then return jsonb_build_object('fout','vul een geldig e-mailadres in, zodat we je kunnen contacteren'); end if;
  if club.te_veel_pogingen() then return jsonb_build_object('fout','te veel pogingen; probeer later opnieuw'); end if;
  insert into club.registratie_meldingen (soort, speler_ids, email, bericht)
  values ('naam in gebruik', v_ids, v_email, left(btrim(coalesce(p_bericht,'')), 500));
  delete from club.registratie_sleutels where token_hash = encode(extensions.digest(p_sleutel,'sha256'),'hex');
  return jsonb_build_object('ok', true);
end $$;

-- ------------------------------------------------------------------ 5. publiek: aanmelden met e-mail + wachtwoord
-- Gezinnen mogen één e-mailadres delen. Past het wachtwoord bij meerdere leden: keuze tussen die namen.
create or replace function public.club_login_wachtwoord(p_email text, p_wachtwoord text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_email text := club.email_norm(p_email); v_ok int[]; v_blok timestamptz;
begin
  select max(geblokkeerd_tot) into v_blok from club.accounts where email = v_email;
  if v_blok is not null and v_blok > now() then
    return jsonb_build_object('fout','te veel pogingen; probeer opnieuw na ' || to_char(v_blok at time zone 'Europe/Brussels','HH24:MI'));
  end if;
  select array_agg(a.speler_id order by a.speler_id) into v_ok
    from club.accounts a
   where a.email = v_email
     and a.wachtwoord_hash = extensions.crypt(coalesce(p_wachtwoord,''), a.wachtwoord_hash)
     and exists (select 1 from club.v_lid v where v.speler_id = a.speler_id);
  if v_ok is null then
    if exists (select 1 from club.accounts a where a.email = v_email
                 and a.wachtwoord_hash = extensions.crypt(coalesce(p_wachtwoord,''), a.wachtwoord_hash)) then
      return jsonb_build_object('fout','je lidmaatschap is niet meer actief. Hernieuw je lidmaatschap of neem contact op met de padelcommissie');
    end if;
    if not exists (select 1 from club.accounts where email = v_email) then
      perform extensions.crypt('x', extensions.gen_salt('bf', 10));     -- zelfde rekentijd
    end if;
    update club.accounts set mislukte_pogingen = mislukte_pogingen + 1,
      geblokkeerd_tot = case when mislukte_pogingen + 1 >= 5 then now() + interval '15 minutes' end
     where email = v_email;
    return jsonb_build_object('fout','e-mailadres of wachtwoord klopt niet');
  end if;
  update club.accounts set mislukte_pogingen = 0, geblokkeerd_tot = null where email = v_email;
  if array_length(v_ok, 1) = 1 then
    return jsonb_build_object('token', club.maak_sessie(v_ok[1]));
  end if;
  return jsonb_build_object('kies', (select jsonb_agg(jsonb_build_object('naam', club.naam(i),
           'sleutel', club.maak_sleutel('login', array[i], 5)) order by club.naam(i)) from unnest(v_ok) i));
end $$;

create or replace function public.club_login_kies(p_sleutel text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_ids int[] := club.lees_sleutel('login', p_sleutel);
begin
  if v_ids is null then return jsonb_build_object('fout','meld opnieuw aan'); end if;
  delete from club.registratie_sleutels where token_hash = encode(extensions.digest(p_sleutel,'sha256'),'hex');
  if not exists (select 1 from club.v_lid where speler_id = v_ids[1]) then return jsonb_build_object('fout','meld opnieuw aan'); end if;
  return jsonb_build_object('token', club.maak_sessie(v_ids[1]));
end $$;

-- ------------------------------------------------------------------ 6. publiek: wachtwoordlink (gemaakt door de beheerder)
create or replace function public.club_wachtwoord_link_info(p_link text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select jsonb_build_object('naam', club.naam(l.speler_id),
              'heeft_account', exists (select 1 from club.accounts a where a.speler_id = l.speler_id))
       from club.wachtwoord_links l
      where l.token_hash = encode(extensions.digest(coalesce(p_link,''),'sha256'),'hex')
        and l.gebruikt_op is null and l.verloopt > now()
        and exists (select 1 from club.v_lid v where v.speler_id = l.speler_id)),
    jsonb_build_object('fout','deze link is ongeldig, al gebruikt of verlopen'))
$$;

create or replace function public.club_wachtwoord_link_gebruik(p_link text, p_wachtwoord text, p_email text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare l club.wachtwoord_links; a club.accounts; v_email text := club.email_norm(p_email);
begin
  select * into l from club.wachtwoord_links
   where token_hash = encode(extensions.digest(coalesce(p_link,''),'sha256'),'hex')
     and gebruikt_op is null and verloopt > now() for update;
  if l.speler_id is null or not exists (select 1 from club.v_lid where speler_id = l.speler_id) then
    return jsonb_build_object('fout','deze link is ongeldig, al gebruikt of verlopen');
  end if;
  if length(coalesce(p_wachtwoord,'')) < 10 then return jsonb_build_object('fout','het wachtwoord moet minstens 10 tekens hebben'); end if;
  if v_email is not null and not club.email_geldig(v_email) then return jsonb_build_object('fout','geen geldig e-mailadres'); end if;
  select * into a from club.accounts where speler_id = l.speler_id;
  if a.speler_id is null and v_email is null then return jsonb_build_object('fout','vul je e-mailadres in'); end if;
  insert into club.accounts (speler_id, email, wachtwoord_hash, herkomst)
  values (l.speler_id, coalesce(v_email, a.email), extensions.crypt(p_wachtwoord, extensions.gen_salt('bf', 10)), 'link')
  on conflict (speler_id) do update set wachtwoord_hash = excluded.wachtwoord_hash, email = excluded.email,
     mislukte_pogingen = 0, geblokkeerd_tot = null;
  update club.wachtwoord_links set gebruikt_op = now() where token_hash = l.token_hash;
  delete from club.sessies where speler_id = l.speler_id;          -- andere sessies van dit lid beëindigen
  insert into club.logboek (door, actie, speler_id, detail) values (l.speler_id, 'wachtwoord ingesteld via link', l.speler_id, null);
  return jsonb_build_object('token', club.maak_sessie(l.speler_id));
end $$;

-- ------------------------------------------------------------------ 7. aangemeld lid: Profiel → aanmelden met wachtwoord
-- p_actie: 'status' | 'instellen' (wie nu met een code aanmeldt) | 'wijzig' (huidig wachtwoord nodig)
create or replace function public.club_account(p_token text, p_actie text default 'status',
  p_email text default null, p_wachtwoord text default null, p_oud text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token); a club.accounts; v_email text := club.email_norm(p_email);
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  select * into a from club.accounts where speler_id = me;
  if p_actie = 'status' then
    return jsonb_build_object('heeft_account', a.speler_id is not null, 'email', a.email,
      'heeft_code', exists (select 1 from club.toegang where speler_id = me));
  end if;
  if nullif(current_setting('club.voorbeeld', true), '') is not null then
    return jsonb_build_object('fout','niet mogelijk in de voorbeeldweergave');
  end if;
  if length(coalesce(p_wachtwoord,'')) < 10 then return jsonb_build_object('fout','het wachtwoord moet minstens 10 tekens hebben'); end if;
  if v_email is not null and not club.email_geldig(v_email) then return jsonb_build_object('fout','geen geldig e-mailadres'); end if;
  if p_actie = 'instellen' and a.speler_id is null then
    if v_email is null then return jsonb_build_object('fout','vul je e-mailadres in'); end if;
    insert into club.accounts (speler_id, email, wachtwoord_hash, herkomst)
    values (me, v_email, extensions.crypt(p_wachtwoord, extensions.gen_salt('bf', 10)), 'profiel');
    insert into club.logboek (door, actie, speler_id, detail) values (me, 'wachtwoord ingesteld (profiel)', me, null);
    return jsonb_build_object('ok', true);
  elsif p_actie = 'wijzig' and a.speler_id is not null then
    if a.wachtwoord_hash <> extensions.crypt(coalesce(p_oud,''), a.wachtwoord_hash) then
      return jsonb_build_object('fout','huidig wachtwoord klopt niet');
    end if;
    update club.accounts set wachtwoord_hash = extensions.crypt(p_wachtwoord, extensions.gen_salt('bf', 10)),
      email = coalesce(v_email, email) where speler_id = me;
    insert into club.logboek (door, actie, speler_id, detail) values (me, 'wachtwoord gewijzigd', me, null);
    return jsonb_build_object('ok', true);
  end if;
  return jsonb_build_object('fout','onbekende actie');
exception when others then
  return jsonb_build_object('fout', sqlerrm);
end $$;

-- ------------------------------------------------------------------ 8. beheer
create or replace function public.club_beheer_registraties(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token);
begin
  if me is null or not club.heeft(me, array['beheerder']) then return jsonb_build_object('fout','enkel voor beheerders'); end if;
  return jsonb_build_object(
    'instelling', (select jsonb_build_object('open', open, 'min_leeftijd', min_leeftijd) from club.registratie_instelling where id = 1),
    'lidjaar', club.huidig_lidjaar(),
    'tellers', jsonb_build_object(
      'accounts', (select count(*) from club.accounts a where exists (select 1 from club.v_lid v where v.speler_id = a.speler_id)),
      'leden', (select count(*) from club.v_lid),
      'open_meldingen', (select count(*) from club.registratie_meldingen where afgehandeld_op is null),
      'geboortejaren', (select count(*) from club.lid_gegevens where geboortejaar is not null),
      'dubbele_namen', (select count(*) from (select club.naam_sleutel(naam) from club.v_lid group by 1 having count(*) > 1) d),
      'gearchiveerd', (select count(*) from club.accounts a where not exists (select 1 from club.v_lid v where v.speler_id = a.speler_id))),
    'meldingen', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'soort', m.soort, 'email', m.email, 'bericht', m.bericht,
        'aangemaakt', m.aangemaakt,
        'leden', (select jsonb_agg(jsonb_build_object('speler_id', i, 'naam', club.naam(i),
                    'geboortejaar', (select geboortejaar from club.lid_gegevens where speler_id = i),
                    'account', (select email from club.accounts where speler_id = i)) order by i)
                    from unnest(m.speler_ids) i)) order by m.aangemaakt)
      from club.registratie_meldingen m where m.afgehandeld_op is null), '[]'::jsonb),
    'dubbel', coalesce((select jsonb_agg(jsonb_build_object('speler_id', v.speler_id, 'naam', v.naam,
        'geboortejaar', g.geboortejaar, 'lidnummer', g.lidnummer) order by v.naam, v.speler_id)
      from club.v_lid v left join club.lid_gegevens g using (speler_id)
      where club.naam_sleutel(v.naam) in (select club.naam_sleutel(naam) from club.v_lid group by 1 having count(*) > 1)), '[]'::jsonb));
end $$;

create or replace function public.club_beheer_melding_af(p_token text, p_id bigint)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token);
begin
  if me is null or not club.heeft(me, array['beheerder']) then return jsonb_build_object('fout','enkel voor beheerders'); end if;
  update club.registratie_meldingen set afgehandeld_door = me, afgehandeld_op = now() where id = p_id and afgehandeld_op is null;
  if not found then return jsonb_build_object('fout','melding niet gevonden'); end if;
  insert into club.logboek (door, actie, speler_id, detail) values (me, 'registratiemelding afgehandeld', null, p_id::text);
  return jsonb_build_object('ok', true);
exception when others then return jsonb_build_object('fout', sqlerrm);
end $$;

create or replace function public.club_beheer_registratie_instelling(p_token text, p_open boolean, p_min_leeftijd int)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token);
begin
  if me is null or not club.heeft(me, array['beheerder']) then return jsonb_build_object('fout','enkel voor beheerders'); end if;
  update club.registratie_instelling set open = coalesce(p_open, open), min_leeftijd = p_min_leeftijd,
         gewijzigd_door = me, gewijzigd_op = now() where id = 1;
  insert into club.logboek (door, actie, speler_id, detail)
  values (me, 'registratie-instelling gewijzigd', null, 'open=' || coalesce(p_open::text,'-') || ', min_leeftijd=' || coalesce(p_min_leeftijd::text,'geen'));
  return jsonb_build_object('ok', true);
exception when others then return jsonb_build_object('fout', sqlerrm);
end $$;

-- Eenmalige link (24 u) om een (nieuw) wachtwoord te kiezen. De link is maar één keer zichtbaar.
create or replace function public.club_beheer_wachtwoord_link(p_token text, p_speler int)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token); v_link text := encode(extensions.gen_random_bytes(24),'hex');
begin
  if me is null or not club.heeft(me, array['beheerder']) then return jsonb_build_object('fout','enkel voor beheerders'); end if;
  if not exists (select 1 from club.v_lid where speler_id = p_speler) then return jsonb_build_object('fout','geen lid in het lopende lidjaar'); end if;
  update club.wachtwoord_links set verloopt = now() where speler_id = p_speler and gebruikt_op is null and verloopt > now();
  insert into club.wachtwoord_links (token_hash, speler_id, gemaakt_door, verloopt)
  values (encode(extensions.digest(v_link,'sha256'),'hex'), p_speler, me, now() + interval '24 hours');
  insert into club.logboek (door, actie, speler_id, detail) values (me, 'wachtwoordlink gemaakt', p_speler, null);
  return jsonb_build_object('naam', club.naam(p_speler), 'link', v_link,
    'heeft_account', exists (select 1 from club.accounts where speler_id = p_speler));
exception when others then return jsonb_build_object('fout', sqlerrm);
end $$;

-- Account intrekken (bv. iemand registreerde zich per vergissing onder een andere naam). Code blijft ongemoeid.
create or replace function public.club_beheer_account_intrekken(p_token text, p_speler int)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token); v_email text;
begin
  if me is null or not club.heeft(me, array['beheerder']) then return jsonb_build_object('fout','enkel voor beheerders'); end if;
  delete from club.accounts where speler_id = p_speler returning email into v_email;
  if v_email is null then return jsonb_build_object('fout','geen account voor dit lid'); end if;
  delete from club.sessies where speler_id = p_speler;
  insert into club.logboek (door, actie, speler_id, detail) values (me, 'account ingetrokken', p_speler, null);
  return jsonb_build_object('ok', true);
exception when others then return jsonb_build_object('fout', sqlerrm);
end $$;

-- Lidnummer en geboortejaar manueel invullen (voor dubbele namen, tot de scraper dit doet)
create or replace function public.club_beheer_lid_gegevens(p_token text, p_speler int, p_lidnummer int, p_geboortejaar int)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token);
begin
  if me is null or not club.heeft(me, array['beheerder']) then return jsonb_build_object('fout','enkel voor beheerders'); end if;
  if not exists (select 1 from club.v_lid where speler_id = p_speler) then return jsonb_build_object('fout','geen lid in het lopende lidjaar'); end if;
  insert into club.lid_gegevens (speler_id, lidnummer, geboortejaar, bron, bijgewerkt)
  values (p_speler, p_lidnummer, p_geboortejaar, 'beheer', now())
  on conflict (speler_id) do update set lidnummer = coalesce(excluded.lidnummer, club.lid_gegevens.lidnummer),
     geboortejaar = coalesce(excluded.geboortejaar, club.lid_gegevens.geboortejaar), bron = 'beheer', bijgewerkt = now();
  insert into club.logboek (door, actie, speler_id, detail) values (me, 'lidgegevens ingevuld', p_speler, null);
  return jsonb_build_object('ok', true);
exception when others then return jsonb_build_object('fout', sqlerrm);
end $$;

-- Archief: accounts van wie geen toegang meer heeft (niet hernieuwd) + lopende uitzonderingen
create or replace function public.club_beheer_archief(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token);
begin
  if me is null or not club.heeft(me, array['beheerder']) then return jsonb_build_object('fout','enkel voor beheerders'); end if;
  return jsonb_build_object(
    'bewaren_maanden', (select archief_bewaren_maanden from club.registratie_instelling where id = 1),
    'gearchiveerd', coalesce((select jsonb_agg(jsonb_build_object('speler_id', a.speler_id, 'naam', l.naam, 'email', a.email,
          'laatste_lidjaar', l.jaar) order by l.naam)
        from club.accounts a
        join lateral (select naam, jaar from public.leden x where x.speler_id = a.speler_id order by jaar desc limit 1) l on true
       where not exists (select 1 from club.v_lid v where v.speler_id = a.speler_id)), '[]'::jsonb),
    'uitzonderingen', coalesce((select jsonb_agg(jsonb_build_object('speler_id', u.speler_id,
          'naam', (select naam from public.leden x where x.speler_id = u.speler_id order by jaar desc limit 1),
          'tot', u.tot, 'reden', u.reden, 'door', club.naam(u.door),
          'lopend', u.tot >= (now() at time zone 'Europe/Brussels')::date) order by u.tot desc)
        from club.toegang_uitzonderingen u), '[]'::jsonb));
end $$;

-- Lid uit het archief terug openzetten tot een datum (of een lid zonder lopend lidmaatschap toegang geven).
-- p_tot null = uitzondering stoppen.
create or replace function public.club_beheer_heropen(p_token text, p_speler int, p_tot date, p_reden text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token);
begin
  if me is null or not club.heeft(me, array['beheerder']) then return jsonb_build_object('fout','enkel voor beheerders'); end if;
  if not exists (select 1 from public.leden where speler_id = p_speler) then return jsonb_build_object('fout','onbekend speler-ID'); end if;
  if p_tot is null then
    delete from club.toegang_uitzonderingen where speler_id = p_speler;
    insert into club.logboek (door, actie, speler_id, detail) values (me, 'toegang uitzondering gestopt', p_speler, null);
    return jsonb_build_object('ok', true);
  end if;
  if p_tot < (now() at time zone 'Europe/Brussels')::date then return jsonb_build_object('fout','de datum ligt in het verleden'); end if;
  if p_tot > (now() at time zone 'Europe/Brussels')::date + 366 then return jsonb_build_object('fout','maximaal één jaar vooruit'); end if;
  insert into club.toegang_uitzonderingen (speler_id, tot, reden, door)
  values (p_speler, p_tot, nullif(left(btrim(coalesce(p_reden,'')), 200), ''), me)
  on conflict (speler_id) do update set tot = excluded.tot, reden = excluded.reden, door = me, aangemaakt = now();
  insert into club.logboek (door, actie, speler_id, detail) values (me, 'toegang heropend', p_speler, 'tot ' || p_tot || coalesce(' – ' || p_reden, ''));
  return jsonb_build_object('ok', true);
exception when others then return jsonb_build_object('fout', sqlerrm);
end $$;

-- Archief opruimen: enkel als er een bewaartermijn is ingesteld. Wist e-mailadres en wachtwoord van wie al
-- langer dan de termijn geen toegang meer heeft (gerekend vanaf 1/5 na het laatste lidjaar).
create or replace function public.club_beheer_archief_opruimen(p_token text, p_bewaren_maanden int default null, p_uitvoeren boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token); v_m int; n int;
begin
  if me is null or not club.heeft(me, array['beheerder']) then return jsonb_build_object('fout','enkel voor beheerders'); end if;
  if p_bewaren_maanden is not null then
    update club.registratie_instelling set archief_bewaren_maanden = nullif(p_bewaren_maanden, 0), gewijzigd_door = me, gewijzigd_op = now() where id = 1;
    insert into club.logboek (door, actie, speler_id, detail) values (me, 'bewaartermijn archief', null, coalesce(nullif(p_bewaren_maanden,0)::text || ' maanden', 'niet wissen'));
  end if;
  select archief_bewaren_maanden into v_m from club.registratie_instelling where id = 1;
  if v_m is null then return jsonb_build_object('bewaren_maanden', null, 'te_wissen', 0); end if;
  select count(*) into n from club.accounts a
   where not exists (select 1 from club.v_lid v where v.speler_id = a.speler_id)
     and make_date((select max(jaar) from public.leden x where x.speler_id = a.speler_id) + 1, 5, 1)
         + make_interval(months => v_m) <= (now() at time zone 'Europe/Brussels')::date;
  if p_uitvoeren and n > 0 then
    delete from club.accounts a
     where not exists (select 1 from club.v_lid v where v.speler_id = a.speler_id)
       and make_date((select max(jaar) from public.leden x where x.speler_id = a.speler_id) + 1, 5, 1)
           + make_interval(months => v_m) <= (now() at time zone 'Europe/Brussels')::date;
    insert into club.logboek (door, actie, speler_id, detail) values (me, 'archief opgeruimd', null, n || ' accounts gewist');
  end if;
  return jsonb_build_object('bewaren_maanden', v_m, 'te_wissen', n, 'gewist', case when p_uitvoeren then n else 0 end);
exception when others then return jsonb_build_object('fout', sqlerrm);
end $$;

-- ------------------------------------------------------------------ 9. menu (zichtbaarheid): nieuw tabblad Beheer → Registraties
insert into club.menu (sleutel, ouder, naam, volgorde, toegelaten, vrijgegeven, vast)
values ('beheer.registraties', 'beheer', 'Registraties', 7, array['beheerder'], true, true)
on conflict (sleutel) do nothing;
insert into club.menu_rol (sleutel, rol, zichtbaar) values ('beheer.registraties', 'beheerder', true)
on conflict do nothing;

-- ------------------------------------------------------------------ 10. rechten
do $$ declare f text; begin
  foreach f in array array[
    'public.club_registratie_zoek(text,text)',
    'public.club_registreer(text,text,text,int,text)',
    'public.club_registratie_melden(text,text,text)',
    'public.club_login_wachtwoord(text,text)',
    'public.club_login_kies(text)',
    'public.club_wachtwoord_link_info(text)',
    'public.club_wachtwoord_link_gebruik(text,text,text)',
    'public.club_account(text,text,text,text,text)',
    'public.club_beheer_registraties(text)',
    'public.club_beheer_melding_af(text,bigint)',
    'public.club_beheer_registratie_instelling(text,boolean,int)',
    'public.club_beheer_wachtwoord_link(text,int)',
    'public.club_beheer_account_intrekken(text,int)',
    'public.club_beheer_lid_gegevens(text,int,int,int)',
    'public.club_beheer_archief(text)',
    'public.club_beheer_heropen(text,int,date,text)',
    'public.club_beheer_archief_opruimen(text,int,boolean)'] loop
    execute format('revoke all on function %s from public', f);
    execute format('grant execute on function %s to anon, authenticated', f);
  end loop;
end $$;

-- ------------------------------------------------------------------ terugdraaien (indien nodig)
-- v_lid terug naar de oude regel:
--   create or replace view club.v_lid as select distinct on (speler_id) speler_id, naam, geslacht, padel, jaar from public.leden
--    where jaar >= (select max(jaar) - 1 from public.leden) order by speler_id, jaar desc;
-- drop function public.club_registratie_zoek(text,text), public.club_registreer(text,text,text,int,text),
--   public.club_registratie_melden(text,text,text), public.club_login_wachtwoord(text,text), public.club_login_kies(text),
--   public.club_wachtwoord_link_info(text), public.club_wachtwoord_link_gebruik(text,text,text),
--   public.club_account(text,text,text,text,text), public.club_beheer_registraties(text), public.club_beheer_melding_af(text,bigint),
--   public.club_beheer_registratie_instelling(text,boolean,int), public.club_beheer_wachtwoord_link(text,int),
--   public.club_beheer_account_intrekken(text,int), public.club_beheer_lid_gegevens(text,int,int,int),
--   club.maak_sessie(int), club.lees_sleutel(text,text), club.maak_sleutel(text,int[],int), club.te_veel_pogingen(),
--   club.aanvrager(), club.naam_sleutel(text), club.email_geldig(text), club.email_norm(text);
-- drop table club.accounts, club.registratie_sleutels, club.zoek_pogingen, club.registratie_meldingen,
--   club.wachtwoord_links, club.registratie_instelling, club.lid_gegevens;
-- drop function public.club_beheer_archief(text), public.club_beheer_heropen(text,int,date,text),
--   public.club_beheer_archief_opruimen(text,int,boolean);  (na het terugzetten van v_lid:) drop table club.toegang_uitzonderingen;
-- (club.huidig_lidjaar() en club.toegang_vanaf_jaar() mogen blijven bestaan.)
-- Foreign keys terugzetten kan enkel als alle sessies en agendalinks bij een lid met code horen:
--   delete from club.sessies s where not exists (select 1 from club.toegang t where t.speler_id = s.speler_id);
--   alter table club.sessies add constraint sessies_speler_id_fkey foreign key (speler_id) references club.toegang(speler_id) on delete cascade;
--   (idem voor club.agenda)
