-- =====================================================================
-- Planning thuiswedstrijden interclub (MyBTC › Clubwerking › Interclub) – 15/12/2026
-- Project: padel-interclub (povgjkvmzfrhhaxfanwn) · schema club
-- Beschrijving en beslissingen: 03_Competitie_Interclub_thuisplanning.md (padelcommissie-project)
--
-- Beslissingen (CLM, 15/12/2026)
--  * Per speelweekend alle thuisontmoetingen op een tijdlijn per dag; verslepen naar een ander uur of
--    terreinblok geeft een voorlopige planning. Plannen met blokken van 2u30 op 2 terreinen (ook vrijdag).
--  * De commissie voert de gewijzigde uren in Elit in en vinkt ze af. Na de volgende ophaling bij
--    Tennis Vlaanderen (TV) is het uur bevestigd als het overeenkomt.
--  * Toont TV een ander uur dan gepland: afwijking. TV wint; de ontmoeting staat dan op het uur van TV.
--    Geeft dat een overlap, dan moet dat zichtbaar zijn; zonder overlap mag de commissie het uur van TV
--    bevestigen (de afwijking blijft zichtbaar).
--  * Te boeken terreinen: begin op de slotgrens van dat terrein vóór of op het aanvangsuur; einde minstens
--    30 min marge na 2u30, doorgetrokken tot de volgende slotgrens; vrijdag tot sluiting (22u30).
--  * Enkel achter de clublogin: commissie en beheerder plannen, bestuur kijkt mee.
--  * Najaar 2026 blijft tijdelijk beschikbaar als testperiode (standaarduren per reeks, ophaling gesimuleerd).
--
-- Uitvoeren: eerst dit script, dan pas de pagina interclubplanning/ publiceren.
-- =====================================================================

begin;

-- 1. Menu (zichtbaarheidsmatrix): zichtbaar voor commissie en beheerder; bestuur aan te zetten in Beheer › Zichtbaarheid
insert into club.menu (sleutel, ouder, naam, volgorde, toegelaten, vrijgegeven, vrijgegeven_op, vast) values
  ('interclub.thuisplanning', 'interclub', 'Planning thuiswedstrijden', 10, array['commissie','bestuur','beheerder'], true, now(), false)
on conflict (sleutel) do nothing;
insert into club.menu_rol (sleutel, rol, zichtbaar) values
  ('interclub.thuisplanning', 'commissie', true), ('interclub.thuisplanning', 'beheerder', true)
on conflict (sleutel, rol) do nothing;

-- 2. Tabellen ------------------------------------------------------------
-- Instellingen (regels die per seizoen kunnen wijzigen): aanpassen = update, geen code.
create table if not exists club.icp_instellingen (
  sleutel text primary key,
  waarde jsonb not null,
  bijgewerkt timestamptz not null default now());

-- Periodes met een eigen instelling. Zonder rij: een padelperiode verschijnt vanzelf zodra er nog
-- thuisontmoetingen te spelen zijn. test = standaarduur uit icp_test_standaard, ophaling gesimuleerd.
create table if not exists club.icp_periodes (
  periode_id integer primary key,
  test boolean not null default false,
  zichtbaar boolean not null default true,
  deadline_elit date,                       -- uiterste datum voor uurwijzigingen in Elit (poulefase)
  opmerking text);

-- Enkel voor testperiodes: het standaard aanvangsuur per afdeling (in een echte periode is dat het
-- eerste uur dat de scraper bij TV ophaalde).
create table if not exists club.icp_test_standaard (
  periode_id integer not null references club.icp_periodes(periode_id) on delete cascade,
  afdeling text not null,
  isodow integer not null check (isodow between 1 and 7),
  uur time not null,
  primary key (periode_id, afdeling));

-- Eén rij per thuisontmoeting. Tijden in lokale tijd (Europe/Brussels), zoals public.wedstrijden.datum.
create table if not exists club.icp_ontmoetingen (
  match_id integer primary key,
  periode_id integer not null,
  standaard timestamp not null,             -- eerste uur van TV (of teststandaard)
  gepland timestamp,                        -- uur van de commissie; null = niets gewijzigd
  blok smallint check (blok in (1, 2)),     -- 1 = terrein 1–2, 2 = terrein 3–4; null = automatisch
  elit_op timestamptz,                      -- afgevinkt als ingevoerd in Elit
  elit_door integer,
  elit_uur timestamp,                       -- het uur dat toen ingevoerd is
  afw_van timestamp,                        -- bevestigde afwijking: het uur dat eerst gepland was
  tv_test timestamp,                        -- testperiode: gesimuleerd uur van TV
  tv_test_op timestamptz,                   -- testperiode: moment van de gesimuleerde ophaling
  bijgewerkt timestamptz not null default now(),
  bijgewerkt_door integer);
create index if not exists icp_ontmoetingen_periode on club.icp_ontmoetingen (periode_id);

alter table club.icp_instellingen enable row level security;
alter table club.icp_periodes enable row level security;
alter table club.icp_test_standaard enable row level security;
alter table club.icp_ontmoetingen enable row level security;
revoke all on club.icp_instellingen, club.icp_periodes, club.icp_test_standaard, club.icp_ontmoetingen from public, anon, authenticated;

insert into club.icp_instellingen (sleutel, waarde) values
  ('duur_min', '150'),
  ('marge_min', '30'),
  ('sluit', '"22:30"'),
  ('blokken', '[{"blok":1,"naam":"Terrein 1–2","terreinen":"Padel 1 + 2","slot_start":"08:30","slot_min":60},
                {"blok":2,"naam":"Terrein 3–4","terreinen":"Padel 3 + 4","slot_start":"09:00","slot_min":90}]'),
  ('vensters', '[{"standaard":"19:00","van":"18:00","tot":"20:30"},
                 {"standaard":"09:30","van":"09:00","tot":"12:00"},
                 {"standaard":"14:00","van":"12:00","tot":"15:00"},
                 {"standaard":"17:00","van":"15:00","tot":"18:00"}]'),
  ('vensters_bron', '"Reglement Schweppes Padel Interclub 2026, art. 2.2. Reglement 2027: te verifiëren."')
on conflict (sleutel) do nothing;

-- Testperiode: Najaar Padel 2026 (periode 117). Verwijderen kan pas na akkoord van CLM.
insert into club.icp_periodes (periode_id, test, zichtbaar, opmerking) values
  (117, true, true, 'Testperiode voor de commissie (15/12/2026). Standaarduren per reeks afgeleid uit de najaarsdata.')
on conflict (periode_id) do nothing;
insert into club.icp_test_standaard (periode_id, afdeling, isodow, uur) values
  (117, 'PADEL GEMENGD 5', 5, '19:00'), (117, 'PADEL OPEN 40 6', 6, '09:30'), (117, 'PADEL OPEN 40 5', 6, '14:00'),
  (117, 'PADEL OPEN 40 4', 6, '17:00'), (117, 'PADEL GEMENGD 2', 6, '17:00'), (117, 'PADEL DAMES 40 3', 7, '09:30'),
  (117, 'PADEL GEMENGD 3', 7, '09:30'), (117, 'PADEL DAMES 40 4', 7, '14:00'), (117, 'PADEL DAMES 40 2', 7, '14:00'),
  (117, 'PADEL GEMENGD 4', 7, '14:00')
on conflict (periode_id, afdeling) do nothing;

-- 3. View: elke thuisontmoetingen padel met uur van TV, planning en status --------------------------
-- status: standaard · voorlopig (gepland, nog niet in Elit) · elit (ingevoerd, wacht op ophaling)
--         · bevestigd (TV = gepland) · afwijking (TV toont iets anders dan ingevoerd, of wijzigde zonder planning)
-- effectief: het uur waarop de ontmoeting op het bord staat. Bij een afwijking is dat het uur van TV.
create or replace view club.v_icp as
with b as (
  select w.match_id, w.periode_id, coalesce(pp.test, false) as test, w.ronde, w.afdeling, coalesce(w.gespeeld, false) as gespeeld,
         pl.ploeg_id, pl.naam as ploeg, pl.reeks, pl.kapitein, w.uit_naam as tegenstander,
         w.datum as tv_echt, (w.bijgewerkt at time zone 'UTC') as tv_echt_op,
         i.gepland, i.blok, i.elit_op, i.elit_door, i.elit_uur, i.afw_van, i.tv_test, i.tv_test_op,
         coalesce(i.standaard,
           case when coalesce(pp.test, false) and ts.uur is not null
                then date_trunc('week', w.datum) + make_interval(days => ts.isodow - 1) + ts.uur
                else w.datum end) as standaard
    from public.wedstrijden w
    join public.periodes p on p.periode_id = w.periode_id and p.sport_id = 2
    join public.ploegen pl on pl.ploeg_id = w.thuis_ploeg_id and pl.periode_id = w.periode_id
    left join club.icp_periodes pp on pp.periode_id = w.periode_id
    left join club.icp_ontmoetingen i on i.match_id = w.match_id
    left join club.icp_test_standaard ts on ts.periode_id = w.periode_id and ts.afdeling = w.afdeling
   where w.datum is not null),
c as (
  select b.*, case when b.test then coalesce(b.tv_test, b.standaard) else b.tv_echt end as tv,
         case when b.test then b.tv_test_op else b.tv_echt_op end as tv_op
    from b),
d as (
  select c.*, coalesce(c.gepland, c.standaard) as plan,
         case when c.tv = coalesce(c.gepland, c.standaard)
                then case when c.gepland is null or c.gepland = c.standaard then 'standaard' else 'bevestigd' end
              when c.elit_op is not null then case when c.tv_op is not null and c.tv_op > c.elit_op then 'afwijking' else 'elit' end
              when c.gepland is not null then 'voorlopig'
              else 'afwijking' end as status
    from c)
select d.*, case when d.status = 'afwijking' then d.tv else d.plan end as effectief from d;
revoke all on club.v_icp from public, anon, authenticated;

-- 4. Hulpfuncties --------------------------------------------------------
create or replace function club.icp_lees(p_speler integer) returns boolean
language sql stable security definer set search_path to '' as $$
  select club.heeft(p_speler, array['commissie','bestuur','beheerder'])
$$;
create or replace function club.icp_schrijf(p_speler integer) returns boolean
language sql stable security definer set search_path to '' as $$
  select club.heeft(p_speler, array['commissie','beheerder'])
$$;
create or replace function club.icp_voorbeeld() returns boolean
language sql stable set search_path to '' as $$
  select coalesce(current_setting('club.voorbeeld', true), '') <> ''
$$;
-- Rijen aanmaken voor een periode: legt het standaarduur vast bij de eerste keer dat de planning ze ziet.
create or replace function club.icp_sync(p_periode integer) returns void
language sql security definer set search_path to '' as $$
  insert into club.icp_ontmoetingen (match_id, periode_id, standaard)
  select v.match_id, v.periode_id, v.standaard from club.v_icp v where v.periode_id = p_periode
  on conflict (match_id) do nothing
$$;
create or replace function club.icp_tekst(p_match integer) returns text
language sql stable security definer set search_path to '' as $$
  select v.ploeg || ' – ' || v.tegenstander || ' (' || to_char(v.standaard, 'FMDD/FMMM') || ')' from club.v_icp v where v.match_id = p_match
$$;

-- 5. Publieke functies -----------------------------------------------------
-- Alles voor de pagina: periodes, instellingen en de thuisontmoetingen van één periode.
create or replace function public.club_icp_data(p_token text, p_periode integer default null)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare me int := club.sessie(p_token); v_per int; v_lijst jsonb;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if not club.icp_lees(me) then return jsonb_build_object('fout','enkel voor de padelcommissie en het bestuur'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', x.periode_id, 'naam', x.naam, 'test', x.test, 'deadline_elit', x.deadline_elit, 'opmerking', x.opmerking)
           order by x.test, x.jaar desc, x.periode_id desc), '[]'::jsonb)
    into v_lijst
    from (select p.periode_id, p.naam, p.jaar, coalesce(pp.test, false) as test, pp.deadline_elit, pp.opmerking
            from public.periodes p left join club.icp_periodes pp on pp.periode_id = p.periode_id
           where p.sport_id = 2 and coalesce(pp.zichtbaar, true)
             and (pp.periode_id is not null
                  or exists (select 1 from club.v_icp v where v.periode_id = p.periode_id and not v.gespeeld and v.tv >= current_date))) x;
  select (e->>'id')::int into v_per from jsonb_array_elements(v_lijst) e where (e->>'id')::int = p_periode;
  if v_per is null then v_per := (v_lijst->0->>'id')::int; end if;
  if v_per is not null and not club.icp_voorbeeld() then perform club.icp_sync(v_per); end if;
  return jsonb_build_object(
    'ik', me, 'schrijven', club.icp_schrijf(me) and not club.icp_voorbeeld(), 'voorbeeld', club.icp_voorbeeld(),
    'periodes', v_lijst, 'periode', v_per,
    'instellingen', coalesce((select jsonb_object_agg(sleutel, waarde) from club.icp_instellingen), '{}'::jsonb),
    'laatste_ophaling', (select to_char(max(v.tv_op) at time zone 'Europe/Brussels', 'YYYY-MM-DD"T"HH24:MI') from club.v_icp v where v.periode_id = v_per),
    'ontmoetingen', coalesce((select jsonb_agg(jsonb_build_object(
        'id', v.match_id, 'ronde', v.ronde, 'ploeg', v.ploeg, 'reeks', v.reeks, 'kapitein', v.kapitein, 'tegenstander', club.nette_clubnaam(v.tegenstander),
        'gespeeld', v.gespeeld, 'status', v.status, 'blok', v.blok,
        'standaard', to_char(v.standaard, 'YYYY-MM-DD"T"HH24:MI'), 'gepland', to_char(v.gepland, 'YYYY-MM-DD"T"HH24:MI'),
        'tv', to_char(v.tv, 'YYYY-MM-DD"T"HH24:MI'), 'effectief', to_char(v.effectief, 'YYYY-MM-DD"T"HH24:MI'),
        'elit', v.elit_op is not null, 'elit_uur', to_char(v.elit_uur, 'YYYY-MM-DD"T"HH24:MI'), 'elit_door', club.naam(v.elit_door),
        'afw_van', to_char(v.afw_van, 'YYYY-MM-DD"T"HH24:MI'),
        'gespeeld_uur', case when v.test then to_char(v.tv_echt, 'YYYY-MM-DD"T"HH24:MI') end)
        order by v.standaard, v.match_id)
      from club.v_icp v where v.periode_id = v_per), '[]'::jsonb));
end $$;

-- Eén of meer ontmoetingen op een ander uur of terreinblok zetten (commissie, beheerder).
-- p_items: [{"id": match_id, "uur": "2027-03-13T11:30", "blok": 1}, …]. Zonder "uur": enkel het terreinblok. Alles of niets.
create or replace function public.club_icp_zet(p_token text, p_items jsonb)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare me int := club.sessie(p_token); it jsonb; r club.v_icp; v_uur timestamp; v_blok int; v_nieuw timestamp; n int := 0;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if club.icp_voorbeeld() then return jsonb_build_object('fout','niet mogelijk in voorbeeldmodus'); end if;
  if not club.icp_schrijf(me) then return jsonb_build_object('fout','enkel voor de padelcommissie en beheerders'); end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) not between 1 and 40 then
    return jsonb_build_object('fout','geen geldige lijst'); end if;
  for it in select * from jsonb_array_elements(p_items) loop
    select * into r from club.v_icp where match_id = (it->>'id')::int;
    if not found then raise exception 'onbekende ontmoeting' using errcode = 'P0001'; end if;
    if r.gespeeld and not r.test then raise exception '% is al gespeeld', r.ploeg using errcode = 'P0001'; end if;
    v_blok := (it->>'blok')::int;
    if v_blok is not null and v_blok not in (1, 2) then raise exception 'onbekend terreinblok' using errcode = 'P0001'; end if;
    if coalesce(it->>'uur', '') = '' then
      -- enkel het terreinblok: het uur blijft zoals het is
      insert into club.icp_ontmoetingen as i (match_id, periode_id, standaard, blok, bijgewerkt_door)
      values (r.match_id, r.periode_id, r.standaard, v_blok, me)
      on conflict (match_id) do update set blok = excluded.blok, bijgewerkt = now(), bijgewerkt_door = me;
    else
      v_uur := (it->>'uur')::timestamp;
      if v_uur::date not in (r.standaard::date, r.effectief::date) then raise exception 'het uur moet op de speeldag zelf liggen' using errcode = 'P0001'; end if;
      if extract(minute from v_uur)::int not in (0, 30) or extract(second from v_uur) <> 0 or v_uur::time < time '08:00' or v_uur::time > time '21:00' then
        raise exception 'ongeldig aanvangsuur' using errcode = 'P0001'; end if;
      v_nieuw := nullif(v_uur, r.standaard);
      insert into club.icp_ontmoetingen as i (match_id, periode_id, standaard, gepland, blok, bijgewerkt_door)
      values (r.match_id, r.periode_id, r.standaard, v_nieuw, v_blok, me)
      on conflict (match_id) do update set
        gepland = excluded.gepland, blok = excluded.blok, bijgewerkt = now(), bijgewerkt_door = me,
        elit_op   = case when i.gepland is distinct from excluded.gepland then null else i.elit_op end,
        elit_door = case when i.gepland is distinct from excluded.gepland then null else i.elit_door end,
        elit_uur  = case when i.gepland is distinct from excluded.gepland then null else i.elit_uur end,
        afw_van   = case when i.gepland is distinct from excluded.gepland then null else i.afw_van end;
      if r.gepland is distinct from v_nieuw then
        insert into club.logboek (door, actie, speler_id, detail)
        values (me, 'interclubplanning uur', null, club.icp_tekst(r.match_id) || ': ' || to_char(coalesce(r.gepland, r.standaard), 'HH24"u"MI') || ' → ' || to_char(v_uur, 'HH24"u"MI'));
      end if;
    end if;
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'aantal', n);
exception when sqlstate 'P0001' then
  return jsonb_build_object('fout', sqlerrm);
end $$;

-- Afvinken dat het uur in Elit is ingevoerd (of opnieuw ingevoerd na een afwijking), of het vinkje weghalen.
create or replace function public.club_icp_elit(p_token text, p_match integer, p_aan boolean)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare me int := club.sessie(p_token); r club.v_icp;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if club.icp_voorbeeld() then return jsonb_build_object('fout','niet mogelijk in voorbeeldmodus'); end if;
  if not club.icp_schrijf(me) then return jsonb_build_object('fout','enkel voor de padelcommissie en beheerders'); end if;
  select * into r from club.v_icp where match_id = p_match;
  if not found then return jsonb_build_object('fout','onbekende ontmoeting'); end if;
  if p_aan and r.tv = r.plan then return jsonb_build_object('fout','Tennis Vlaanderen toont dit uur al'); end if;
  insert into club.icp_ontmoetingen as i (match_id, periode_id, standaard, elit_op, elit_door, elit_uur, bijgewerkt_door)
  values (r.match_id, r.periode_id, r.standaard, case when p_aan then clock_timestamp() end, case when p_aan then me end, case when p_aan then r.plan end, me)
  on conflict (match_id) do update set elit_op = excluded.elit_op, elit_door = excluded.elit_door, elit_uur = excluded.elit_uur,
    bijgewerkt = now(), bijgewerkt_door = me;
  insert into club.logboek (door, actie, speler_id, detail)
  values (me, case when p_aan then 'interclubplanning in Elit' else 'interclubplanning Elit ongedaan' end, null,
          club.icp_tekst(r.match_id) || ': ' || to_char(r.plan, 'HH24"u"MI'));
  return jsonb_build_object('ok', true);
end $$;

-- Een afwijking aanvaarden: het uur van TV wordt het geplande uur. Enkel als de terreinen het toelaten.
create or replace function public.club_icp_bevestig(p_token text, p_match integer)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare me int := club.sessie(p_token); r club.v_icp; v_duur interval; v_andere int;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if club.icp_voorbeeld() then return jsonb_build_object('fout','niet mogelijk in voorbeeldmodus'); end if;
  if not club.icp_schrijf(me) then return jsonb_build_object('fout','enkel voor de padelcommissie en beheerders'); end if;
  select * into r from club.v_icp where match_id = p_match;
  if not found then return jsonb_build_object('fout','onbekende ontmoeting'); end if;
  if r.status <> 'afwijking' then return jsonb_build_object('fout','deze ontmoeting heeft geen afwijking'); end if;
  v_duur := make_interval(mins => coalesce((select (waarde #>> '{}')::int from club.icp_instellingen where sleutel = 'duur_min'), 150));
  select count(*) into v_andere from club.v_icp o
   where o.periode_id = r.periode_id and o.match_id <> r.match_id and (o.test or not o.gespeeld)
     and o.effectief < r.tv + v_duur and o.effectief + v_duur > r.tv;
  if v_andere >= 2 then return jsonb_build_object('fout','op dit uur zijn er te weinig terreinen: los eerst de overlap op'); end if;
  insert into club.icp_ontmoetingen as i (match_id, periode_id, standaard, gepland, afw_van, elit_op, elit_door, elit_uur, bijgewerkt_door)
  values (r.match_id, r.periode_id, r.standaard, r.tv, r.plan, clock_timestamp(), me, r.tv, me)
  on conflict (match_id) do update set gepland = excluded.gepland, afw_van = excluded.afw_van,
    elit_op = coalesce(i.elit_op, excluded.elit_op), elit_door = coalesce(i.elit_door, excluded.elit_door), elit_uur = excluded.elit_uur,
    bijgewerkt = now(), bijgewerkt_door = me;
  insert into club.logboek (door, actie, speler_id, detail)
  values (me, 'interclubplanning afwijking bevestigd', null,
          club.icp_tekst(r.match_id) || ': gepland ' || to_char(r.plan, 'HH24"u"MI') || ', TV ' || to_char(r.tv, 'HH24"u"MI'));
  return jsonb_build_object('ok', true);
end $$;

-- Enkel in een testperiode: de ophaling bij TV nabootsen, de gespeelde uren laden of alles terugzetten.
-- p_actie: 'ophaling' · 'ophaling_fout' · 'gespeeld' · 'reset'. p_week = maandag van het speelweekend (null = hele periode).
create or replace function public.club_icp_test(p_token text, p_periode integer, p_actie text, p_week date default null)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare me int := club.sessie(p_token); n int := 0; v_fout int; v_uur timestamp;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if club.icp_voorbeeld() then return jsonb_build_object('fout','niet mogelijk in voorbeeldmodus'); end if;
  if not club.icp_schrijf(me) then return jsonb_build_object('fout','enkel voor de padelcommissie en beheerders'); end if;
  if not exists (select 1 from club.icp_periodes where periode_id = p_periode and test) then
    return jsonb_build_object('fout','dit kan enkel in een testperiode'); end if;
  perform club.icp_sync(p_periode);
  if p_actie = 'reset' then
    update club.icp_ontmoetingen set gepland = null, blok = null, elit_op = null, elit_door = null, elit_uur = null, afw_van = null,
           tv_test = null, tv_test_op = null, bijgewerkt = now(), bijgewerkt_door = me
     where periode_id = p_periode and (p_week is null or date_trunc('week', standaard)::date = p_week);
    get diagnostics n = row_count;
  elsif p_actie = 'gespeeld' then
    update club.icp_ontmoetingen i set gepland = nullif(w.datum, i.standaard), blok = null, elit_op = null, elit_door = null, elit_uur = null,
           afw_van = null, tv_test = null, tv_test_op = null, bijgewerkt = now(), bijgewerkt_door = me
      from public.wedstrijden w
     where w.match_id = i.match_id and i.periode_id = p_periode and w.datum::date = i.standaard::date
       and (p_week is null or date_trunc('week', i.standaard)::date = p_week);
    get diagnostics n = row_count;
  elsif p_actie in ('ophaling', 'ophaling_fout') then
    if p_actie = 'ophaling_fout' then
      select i.match_id, i.elit_uur into v_fout, v_uur from club.icp_ontmoetingen i
       where i.periode_id = p_periode and i.elit_op is not null and coalesce(i.tv_test, i.standaard) is distinct from i.elit_uur
       order by (p_week is not null and date_trunc('week', i.standaard)::date = p_week) desc, i.standaard limit 1;
      if v_fout is null then return jsonb_build_object('fout','vink eerst minstens één wijziging af als ingevoerd in Elit'); end if;
    end if;
    update club.icp_ontmoetingen i
       set tv_test = case when i.match_id = v_fout then v_uur + case when v_uur::time >= time '20:00' then interval '-30 minutes' else interval '30 minutes' end
                          when i.elit_op is not null then i.elit_uur else i.tv_test end,
           tv_test_op = clock_timestamp()
     where i.periode_id = p_periode;
    select count(*) into n from club.v_icp v where v.periode_id = p_periode and v.status = 'bevestigd';
  else
    return jsonb_build_object('fout','onbekende actie');
  end if;
  return jsonb_build_object('ok', true, 'aantal', n, 'fout_bij', v_fout);
end $$;

revoke all on function public.club_icp_data(text,integer), public.club_icp_zet(text,jsonb), public.club_icp_elit(text,integer,boolean),
  public.club_icp_bevestig(text,integer), public.club_icp_test(text,integer,text,date) from public, anon, authenticated;
grant execute on function public.club_icp_data(text,integer), public.club_icp_zet(text,jsonb), public.club_icp_elit(text,integer,boolean),
  public.club_icp_bevestig(text,integer), public.club_icp_test(text,integer,text,date) to anon, authenticated;
revoke all on function club.icp_lees(integer), club.icp_schrijf(integer), club.icp_voorbeeld(), club.icp_sync(integer), club.icp_tekst(integer)
  from public, anon, authenticated;

commit;

-- =====================================================================
-- Beheer
--  * Deadline voor uurwijzigingen in Elit tonen (voorjaar 2027, zodra gekend):
--      insert into club.icp_periodes (periode_id, deadline_elit) values (<periode_id>, date '2027-03-..')
--      on conflict (periode_id) do update set deadline_elit = excluded.deadline_elit;
--  * Vensters of slots aanpassen: update club.icp_instellingen set waarde = '…' where sleutel = 'vensters';
--  * Testperiode najaar 2026 verbergen (na akkoord CLM): update club.icp_periodes set zichtbaar = false where periode_id = 117;
--  * Testplanning wissen: delete from club.icp_ontmoetingen where periode_id = 117;
-- =====================================================================
