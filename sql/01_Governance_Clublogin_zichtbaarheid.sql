-- =====================================================================
-- Clublogin – Zichtbaarheid van menu's per rol (Beheer → Zichtbaarheid)
-- Opgezet 1/12/2026 op vraag van Chris Meert. Beslissingen (CLM, 1/12/2026):
--   1. De matrix VERBERGT alleen. Ze geeft nooit rechten: elke databasefunctie blijft zelf controleren.
--      Een vakje kan enkel aan voor een rol die het onderdeel technisch al mag gebruiken (kolom `toegelaten`).
--   2. Scouting staat in de matrix (submenu van Interclub).
--   3. Het bestuur ziet de commissieverslagen niet.
--   4. Enkel de beheerder mag vinkjes zetten; elke wijziging komt in club.logboek.
-- Extra: per hoofdmenu "vrijgegeven" (uitrol in golven). Niet vrijgegeven = enkel zichtbaar voor beheerders
-- (ook in "Bekijk de app als…", zodat ze kunnen testen).
-- Beheer en Zichtbaarheid blijven altijd zichtbaar voor beheerders (niemand kan zich buitensluiten).
-- Het hoofdmenu Instellingen verbergt enkel zijn submenu's; Kleurmodus blijft altijd zichtbaar.
--
-- Uitvoeren in de SQL Editor van Supabase (padel-interclub). Terugdraaien: onderaan.
-- =====================================================================

-- 1. Tabellen -----------------------------------------------------------
create table if not exists club.menu (
  sleutel     text primary key check (sleutel ~ '^[a-z]+(\.[a-z]+)?$'),
  ouder       text references club.menu(sleutel) on delete cascade,
  naam        text not null,
  volgorde    int  not null default 0,
  toegelaten  text[] not null,              -- rollen die het onderdeel technisch mogen gebruiken
  vrijgegeven boolean not null default true, -- enkel betekenis voor een hoofdmenu (ouder is null)
  vast        boolean not null default false -- altijd zichtbaar voor beheerders, niet aan te passen
);
create table if not exists club.menu_rol (
  sleutel   text references club.menu(sleutel) on delete cascade,
  rol       text not null check (rol = any (array['lid','kapitein','trainer','hoofdcoach','wedstrijdleider','communicatie','commissie','bestuur','beheerder'])),
  zichtbaar boolean not null default true,
  gewijzigd timestamptz not null default now(),
  gewijzigd_door int,
  primary key (sleutel, rol)
);
alter table club.menu enable row level security;
alter table club.menu_rol enable row level security;
revoke all on club.menu, club.menu_rol from public, anon, authenticated;

-- 2. Menu's en startinstelling ----------------------------------------------
-- 'iedereen' = alle negen rollen (elk aangemeld lid heeft minstens de rol lid).
do $$
declare
  alle text[] := array['lid','kapitein','trainer','hoofdcoach','wedstrijdleider','communicatie','commissie','bestuur','beheerder'];
begin
  insert into club.menu (sleutel, ouder, naam, volgorde, toegelaten, vast) values
    ('mybtc',      null, 'MyBTC',                   10, alle, false),
    ('ladder',     null, 'Ladder',                  20, alle, false),
      ('ladder.mijn',        'ladder', 'Mijn ladder',          1, alle, false),
      ('ladder.inschrijven', 'ladder', 'Inschrijven',          2, alle, false),
    ('tornooien',  null, 'Tornooien',               30, alle, false),
    ('lessen',     null, 'Lessen',                  40, alle, false),
      ('lessen.groep',     'lessen', 'Groepslessen',       1, alle, false),
      ('lessen.prive',     'lessen', 'Privéles',           2, alle, false),
      ('lessen.mijn',      'lessen', 'Mijn lessen',        3, alle, false),
      ('lessen.trainer',   'lessen', 'Trainer',            4, array['trainer','hoofdcoach','beheerder'], false),
      ('lessen.overzicht', 'lessen', 'Overzicht coaches',  5, array['hoofdcoach','beheerder'], false),
    ('samen',      null, 'Samen spelen',            50, alle, false),
      ('samen.zoeker',   'samen', 'Spelerszoeker',     1, alle, false),
      ('samen.whatsapp', 'samen', 'WhatsApp-groepen',  2, alle, false),
    ('interclub',  null, 'Interclub en klassement', 60, alle, false),
      ('interclub.kalender',   'interclub', 'Kalender',             1, alle, false),
      ('interclub.resultaten', 'interclub', 'Resultaten',           2, alle, false),
      ('interclub.voorjaar',   'interclub', 'Voorjaarsinterclub',   3, alle, false),
      ('interclub.mijn',       'interclub', 'Mijn ploegen',         4, alle, false),
      ('interclub.eindronde',  'interclub', 'Eindronde',            5, alle, false),
      ('interclub.overzicht',  'interclub', 'Overzicht inschrijvingen', 6, array['commissie','bestuur','beheerder'], false),
      ('interclub.planner',    'interclub', 'Opstellingsplanner',   7, array['kapitein','beheerder'], false),
      ('interclub.scouting',   'interclub', 'Scouting',             8, array['kapitein','beheerder'], false),
      ('interclub.simulator',  'interclub', 'Klassementsimulator',  9, alle, false),
    ('communicatie', null, 'Communicatie',          70, array['communicatie','commissie','bestuur','beheerder'], false),
      ('communicatie.canva', 'communicatie', 'Posts voor Canva', 1, array['communicatie','commissie','bestuur','beheerder'], false),
    ('commissie',  null, 'Padelcommissie',          80, array['commissie','beheerder'], false),
      ('commissie.vergaderingen', 'commissie', 'Vergaderingen',     1, array['commissie','beheerder'], false),
      ('commissie.acties',        'commissie', 'Actiepunten',       2, array['commissie','beheerder'], false),
      ('commissie.beslissingen',  'commissie', 'Beslissingen',      3, array['commissie','beheerder'], false),
      ('commissie.bijdrage',      'commissie', 'Interclubbijdrage', 4, array['commissie','beheerder'], false),
    ('kalender',   null, 'Clubkalender',            90, alle, false),
    ('instellingen', null, 'Instellingen',         100, alle, false),
      ('instellingen.mybtc',     'instellingen', 'Overzicht MyBTC',     1, alle, false),
      ('instellingen.agenda',    'instellingen', 'Agenda koppelen',     2, alle, false),
      ('instellingen.meldingen', 'instellingen', 'Meldingen',           3, alle, false),
      ('instellingen.app',       'instellingen', 'App installeren',     4, alle, false),
      ('instellingen.voorbeeld', 'instellingen', 'Bekijk de app als…',  5, array['beheerder'], true),
    ('beheer',     null, 'Beheer',                 110, array['beheerder'], true),
      ('beheer.leden',         'beheer', 'Leden en codes',    1, array['beheerder'], true),
      ('beheer.kapiteins',     'beheer', 'Kapiteins',         2, array['beheerder'], true),
      ('beheer.logboek',       'beheer', 'Logboek',           3, array['beheerder'], true),
      ('beheer.gebruik',       'beheer', 'Gebruik',           4, array['beheerder'], true),
      ('beheer.whatsapp',      'beheer', 'WhatsApp-groepen',  5, array['beheerder'], true),
      ('beheer.zichtbaarheid', 'beheer', 'Zichtbaarheid',     6, array['beheerder'], true)
  on conflict (sleutel) do nothing;

  -- Startinstelling: alles wat toegelaten is, staat aan; Scouting enkel voor de beheerder (nu enkel eigen ploeg).
  insert into club.menu_rol (sleutel, rol, zichtbaar)
  select m.sleutel, r, not (m.sleutel = 'interclub.scouting' and r = 'kapitein')
    from club.menu m cross join unnest(m.toegelaten) r
  on conflict (sleutel, rol) do nothing;
end $$;

-- 3. Hulpfuncties (niet publiek) ---------------------------------------------
-- Rollen van de sessie, zoals club_mij ze toont (voorbeeldmodus volgt de gekozen rol). Iedereen is minstens 'lid'.
create or replace function club.menu_rollen(p_speler int)
returns text[] language plpgsql stable security definer set search_path = '' as $$
declare vb text := nullif(current_setting('club.voorbeeld', true), ''); r text[];
begin
  if vb is not null then
    r := coalesce(club.voorbeeld_rollen(vb), array[]::text[]);
  else
    r := coalesce((select array_agg(rol) from club.rollen where speler_id = p_speler), array[]::text[]);
    if club.heeft(p_speler, array['kapitein']) then r := array_append(r, 'kapitein'); end if;
  end if;
  return array(select distinct x from unnest(array_append(r, 'lid')) x);
end $$;

-- Zichtbare sleutels voor een speler. Een submenu is zichtbaar als zijn hoofdmenu zichtbaar is.
create or replace function club.menu_zichtbaar(p_speler int)
returns text[] language plpgsql stable security definer set search_path = '' as $$
declare
  rollen text[] := club.menu_rollen(p_speler);
  echt_beheerder boolean := exists (select 1 from club.rollen where speler_id = p_speler and rol = 'beheerder');
  vb boolean := coalesce(current_setting('club.voorbeeld', true), '') <> '';
begin
  return array(
    with zicht as (
      select m.sleutel, m.ouder,
             -- vast: altijd zichtbaar voor een echte beheerder buiten de voorbeeldmodus;
             -- "Bekijk de app als…" ook in de voorbeeldmodus (zoals vandaag), anders kan hij niet wisselen
             (m.vast and echt_beheerder and (not vb or m.sleutel = 'instellingen.voorbeeld'))
             or exists (select 1 from club.menu_rol mr
                         where mr.sleutel = m.sleutel and mr.zichtbaar and mr.rol = any (rollen)
                           and mr.rol = any (m.toegelaten)) as aan
        from club.menu m
    )
    select z.sleutel from zicht z
      join club.menu h on h.sleutel = coalesce(z.ouder, z.sleutel)
      join zicht hz on hz.sleutel = h.sleutel
     where z.aan
       and (hz.aan or (z.sleutel = 'instellingen.voorbeeld' and echt_beheerder))
       and (h.vrijgegeven or echt_beheerder)
     order by z.sleutel);
end $$;

revoke all on function club.menu_rollen(int), club.menu_zichtbaar(int) from public, anon, authenticated;

-- 4. Publieke functies ----------------------------------------------------------
-- Voor elke pagina: welke menu's mag deze sessie zien?
create or replace function public.club_menu(p_token text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare me int := club.sessie(p_token);
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  return jsonb_build_object(
    'zichtbaar', to_jsonb(club.menu_zichtbaar(me)),
    'alle', coalesce((select jsonb_agg(sleutel) from club.menu), '[]'::jsonb));
end $$;

-- Beheer: volledige matrix
create or replace function public.club_beheer_zichtbaarheid(p_token text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare me int := club.sessie(p_token);
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if not exists (select 1 from club.rollen where speler_id = me and rol = 'beheerder') then
    return jsonb_build_object('fout','enkel voor beheerders'); end if;
  return jsonb_build_object(
    'rollen', to_jsonb(array['lid','kapitein','trainer','hoofdcoach','wedstrijdleider','communicatie','commissie','bestuur','beheerder']),
    'menu', coalesce((select jsonb_agg(jsonb_build_object(
        'sleutel', m.sleutel, 'ouder', m.ouder, 'naam', m.naam, 'vrijgegeven', m.vrijgegeven, 'vast', m.vast,
        'toegelaten', to_jsonb(m.toegelaten),
        'aan', coalesce((select jsonb_agg(mr.rol) from club.menu_rol mr where mr.sleutel = m.sleutel and mr.zichtbaar), '[]'::jsonb))
        order by coalesce(h.volgorde, m.volgorde), m.ouder nulls first, m.volgorde)
      from club.menu m left join club.menu h on h.sleutel = m.ouder), '[]'::jsonb));
end $$;

-- Beheer: één vakje aan of uit (p_rol) of een hoofdmenu vrijgeven (p_rol = null, p_aan = vrijgegeven)
create or replace function public.club_beheer_zichtbaarheid_zet(p_token text, p_sleutel text, p_rol text, p_aan boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token); m club.menu;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if coalesce(current_setting('club.voorbeeld', true), '') <> '' then return jsonb_build_object('fout','niet mogelijk in voorbeeldmodus'); end if;
  if not exists (select 1 from club.rollen where speler_id = me and rol = 'beheerder') then
    return jsonb_build_object('fout','enkel voor beheerders'); end if;
  select * into m from club.menu where sleutel = p_sleutel;
  if not found then return jsonb_build_object('fout','onbekend menu'); end if;
  if m.vast then return jsonb_build_object('fout','dit onderdeel blijft altijd zichtbaar voor beheerders'); end if;
  if p_aan is null then return jsonb_build_object('fout','aan of uit ontbreekt'); end if;

  if p_rol is null then
    if m.ouder is not null then return jsonb_build_object('fout','enkel een hoofdmenu kan vrijgegeven worden'); end if;
    update club.menu set vrijgegeven = p_aan where sleutel = p_sleutel;
    insert into club.logboek (door, actie, speler_id, detail)
    values (me, case when p_aan then 'menu vrijgegeven' else 'menu niet vrijgegeven' end, me, p_sleutel);
    return jsonb_build_object('ok', true);
  end if;

  if not (p_rol = any (m.toegelaten)) then
    return jsonb_build_object('fout','deze rol mag dit onderdeel niet gebruiken; de matrix kan enkel verbergen'); end if;
  insert into club.menu_rol (sleutel, rol, zichtbaar, gewijzigd, gewijzigd_door)
  values (p_sleutel, p_rol, p_aan, now(), me)
  on conflict (sleutel, rol) do update set zichtbaar = excluded.zichtbaar, gewijzigd = now(), gewijzigd_door = me;
  insert into club.logboek (door, actie, speler_id, detail)
  values (me, case when p_aan then 'menu zichtbaar' else 'menu verborgen' end, me, p_sleutel || ' · ' || p_rol);
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public.club_menu(text), public.club_beheer_zichtbaarheid(text),
  public.club_beheer_zichtbaarheid_zet(text,text,text,boolean) from public;
grant execute on function public.club_menu(text), public.club_beheer_zichtbaarheid(text),
  public.club_beheer_zichtbaarheid_zet(text,text,text,boolean) to anon, authenticated;

-- 5. Controle (alleen lezen) -------------------------------------------------------
-- select m.sleutel, m.vrijgegeven, array_agg(mr.rol order by mr.rol) filter (where mr.zichtbaar) as zichtbaar_voor
--   from club.menu m left join club.menu_rol mr using (sleutel) group by 1,2 order by 1;

-- =====================================================================
-- TERUGDRAAIEN (enkel indien nodig)
-- drop function if exists public.club_beheer_zichtbaarheid_zet(text,text,text,boolean);
-- drop function if exists public.club_beheer_zichtbaarheid(text);
-- drop function if exists public.club_menu(text);
-- drop function if exists club.menu_zichtbaar(int);
-- drop function if exists club.menu_rollen(int);
-- drop table if exists club.menu_rol; drop table if exists club.menu;
-- =====================================================================
