-- =====================================================================
-- Vrijwilligersplanning tornooien (MyBTC) – 15/12/2026
-- Project: padel-interclub (povgjkvmzfrhhaxfanwn) · schema club
-- Voorstel en beslissingen: 04_Tornooien_Planning_vrijwilligers_2027.md (padelcommissie-project)
--
-- Beslissingen (CLM, 15/12/2026)
--  * Nieuwe rol 'vrijwilliger'; enkel de beheerder kent ze toe (Beheer › Leden en rollen).
--  * Zien en gebruiken: vrijwilliger, commissie, beheerder. Vrijwilligers zien elkaars namen.
--  * Enkel leden. Commissie en beheerder kunnen een lid manueel aan een shift toevoegen.
--  * Uitschrijven kan tot 7 dagen voor de shift; daarna enkel "vervanging vragen".
--    Elke uitschrijving of vraag om vervanging = melding aan alle beheerders en de
--    wedstrijdleider van dat tornooi.
--  * Wedstrijdleider-shifts enkel voor wie de rol wedstrijdleider heeft.
--  * Geen gedeelde planning met KOTK; geen taak op- en afbouw.
--
-- Uitvoeren: eerst dit script, dan pas de pagina vrijwilligers/ publiceren.
-- Het menu 'vrijwilligers' start NIET vrijgegeven: enkel beheerders zien het tot
-- het in Beheer › Zichtbaarheid wordt vrijgegeven.
-- =====================================================================

begin;

-- 1. Rol 'vrijwilliger' --------------------------------------------------
alter table club.rollen drop constraint rollen_rol_check;
alter table club.rollen add constraint rollen_rol_check check (rol = any (array[
  'commissie','bestuur','wedstrijdleider','beheerder','trainer','hoofdcoach','communicatie','vrijwilliger']));

alter table club.sessies drop constraint sessies_voorbeeld_rol_check;
alter table club.sessies add constraint sessies_voorbeeld_rol_check check (voorbeeld_rol = any (array[
  'lid','kapitein','trainer','hoofdcoach','commissie','bestuur','communicatie','vrijwilliger']));

create or replace function club.voorbeeld_rollen(p_rol text)
returns text[] language sql immutable set search_path to '' as $$
  select case p_rol
    when 'lid'          then array[]::text[]
    when 'kapitein'     then array['kapitein']
    when 'trainer'      then array['trainer']
    when 'hoofdcoach'   then array['hoofdcoach','trainer']
    when 'commissie'    then array['commissie']
    when 'bestuur'      then array['bestuur']
    when 'communicatie' then array['communicatie']
    when 'vrijwilliger' then array['vrijwilliger']
  end
$$;

create or replace function public.club_beheer_rol(p_token text, p_speler integer, p_rol text, p_aan boolean)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare me int := club.sessie(p_token);
begin
  if me is null or not club.heeft(me, array['beheerder']) then return jsonb_build_object('fout','enkel voor beheerders'); end if;
  if p_rol not in ('commissie','bestuur','wedstrijdleider','beheerder','trainer','hoofdcoach','communicatie','vrijwilliger') then return jsonb_build_object('fout','onbekende rol'); end if;
  if not exists (select 1 from club.v_lid where speler_id = p_speler) then return jsonb_build_object('fout','geen lid'); end if;
  if p_rol = 'beheerder' and not p_aan and p_speler = me then return jsonb_build_object('fout','je kunt je eigen beheerdersrol niet intrekken'); end if;
  if p_aan then
    insert into club.rollen (speler_id, rol, toegekend_door) values (p_speler, p_rol, me) on conflict do nothing;
  else
    delete from club.rollen where speler_id = p_speler and rol = p_rol;
  end if;
  insert into club.logboek (door, actie, speler_id, detail) values (me, case when p_aan then 'rol toegekend' else 'rol ingetrokken' end, p_speler, p_rol);
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.club_beheer_zichtbaarheid(p_token text)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare me int := club.sessie(p_token);
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if not exists (select 1 from club.rollen where speler_id = me and rol = 'beheerder') then
    return jsonb_build_object('fout','enkel voor beheerders'); end if;
  return jsonb_build_object(
    'rollen', to_jsonb(array['lid','kapitein','trainer','hoofdcoach','wedstrijdleider','vrijwilliger','communicatie','commissie','bestuur','beheerder']),
    'menu', coalesce((select jsonb_agg(jsonb_build_object(
        'sleutel', m.sleutel, 'ouder', m.ouder, 'naam', m.naam, 'vrijgegeven', m.vrijgegeven,
        'vrijgegeven_op', m.vrijgegeven_op, 'vast', m.vast, 'toegelaten', to_jsonb(m.toegelaten),
        'aan', coalesce((select jsonb_agg(mr.rol) from club.menu_rol mr where mr.sleutel = m.sleutel and mr.zichtbaar), '[]'::jsonb))
        order by coalesce(h.volgorde, m.volgorde), m.ouder nulls first, m.volgorde)
      from club.menu m left join club.menu h on h.sleutel = m.ouder), '[]'::jsonb));
end $$;

create or replace function public.club_mij(p_token text)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare
  me  int  := club.sessie(p_token);
  vb  text := nullif(current_setting('club.voorbeeld', true), '');
  echt_beheerder boolean;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  echt_beheerder := exists (select 1 from club.rollen where speler_id = me and rol = 'beheerder');
  return jsonb_build_object(
    'naam', club.naam(me),
    'rollen', case when vb is null
                then coalesce((select jsonb_agg(rol order by rol) from club.rollen where speler_id = me), '[]')
                else to_jsonb(club.voorbeeld_rollen(vb)) end,
    'kapitein_van', case when club.heeft(me, array['kapitein'])
                then coalesce((select jsonb_agg(jsonb_build_object('ploeg_id',ploeg_id,'ploeg',ploeg,'reeks',reeks) order by ploeg)
                                 from club.v_kapiteins where speler_id = me), '[]')
                else '[]'::jsonb end,
    'voorbeeld', vb,
    'kan_voorbeeld', echt_beheerder,
    'onderdelen', jsonb_build_object(
      'tornooien', true, 'klassement', true, 'lessen', true, 'interclub', true,
      'trainer', club.heeft(me, array['trainer']),
      'hoofdcoach', club.heeft(me, array['hoofdcoach']),
      'ploegen', club.heeft(me, array['kapitein']),
      'intern', club.heeft(me, array['commissie','bestuur']),
      'interclub_beheer', club.heeft(me, array['commissie','bestuur']),
      'commissie', club.heeft(me, array['commissie']),
      'communicatie', club.heeft(me, array['communicatie','commissie','bestuur']),
      'vrijwilligers', club.heeft(me, array['vrijwilliger','commissie','beheerder']),
      'vrijwilligers_beheer', club.heeft(me, array['commissie','beheerder']),
      'beheer', club.heeft(me, array['beheerder'])));
end $$;

-- 2. Menu (zichtbaarheidsmatrix) ------------------------------------------
alter table club.menu_rol drop constraint menu_rol_rol_check;
alter table club.menu_rol add constraint menu_rol_rol_check check (rol = any (array[
  'lid','kapitein','trainer','hoofdcoach','wedstrijdleider','vrijwilliger','communicatie','commissie','bestuur','beheerder']));
insert into club.menu (sleutel, ouder, naam, volgorde, toegelaten, vrijgegeven, vast) values
  ('vrijwilligers', null, 'Vrijwilligers', 75, array['vrijwilliger','commissie','beheerder'], false, false),
  ('vrijwilligers.planning', 'vrijwilligers', 'Planning', 1, array['vrijwilliger','commissie','beheerder'], true, false),
  ('vrijwilligers.mijn', 'vrijwilligers', 'Mijn shifts', 2, array['vrijwilliger','commissie','beheerder'], true, false),
  ('vrijwilligers.beheer', 'vrijwilligers', 'Beheer', 3, array['commissie','beheerder'], true, false)
on conflict (sleutel) do nothing;
insert into club.menu_rol (sleutel, rol, zichtbaar)
select m.sleutel, r, true from club.menu m, unnest(m.toegelaten) r
 where m.sleutel like 'vrijwilligers%'
on conflict (sleutel, rol) do nothing;

-- 3. Tabellen ------------------------------------------------------------
create table if not exists club.vrw_tornooien (
  id serial primary key,
  naam text not null,
  eerste_dag date not null,
  laatste_dag date not null,
  wedstrijdleider integer,                 -- krijgt de meldingen van dit tornooi
  elit_id integer,                         -- public.tornooien.tornooi_id zodra gekend
  check (laatste_dag >= eerste_dag));
-- Bewust niet 'van'/'tot': die namen zijn variabelen in club_mijn_week en club.agenda_ics.
create table if not exists club.vrw_taken (
  code text primary key,
  naam text not null,
  omschrijving text,
  vereist_rol text,                        -- bv. 'wedstrijdleider'
  volgorde integer not null default 0);
create table if not exists club.vrw_shifts (
  id bigserial primary key,
  tornooi integer not null references club.vrw_tornooien(id) on delete cascade,
  taak text not null references club.vrw_taken(code),
  start timestamp not null,                -- lokale tijd (Europe/Brussels)
  einde timestamp not null,
  aantal integer not null default 1 check (aantal between 1 and 10),
  opmerking text,
  aangemaakt timestamptz not null default now(),
  aangemaakt_door integer,
  check (einde > start));
create table if not exists club.vrw_inschrijvingen (
  id bigserial primary key,
  shift bigint not null references club.vrw_shifts(id) on delete cascade,
  speler integer not null,
  status text not null default 'ingeschreven' check (status in ('ingeschreven','afgemeld')),
  opmerking text,
  vervanging_gevraagd timestamptz,
  vervanging_reden text,
  ingeschreven_op timestamptz not null default now(),
  ingeschreven_door integer,               -- ≠ speler: toegewezen door commissie/beheerder
  afgemeld_op timestamptz);
create unique index if not exists vrw_inschrijvingen_actief on club.vrw_inschrijvingen (shift, speler) where status = 'ingeschreven';
create index if not exists vrw_shifts_start on club.vrw_shifts (start);

alter table club.vrw_tornooien enable row level security;
alter table club.vrw_taken enable row level security;
alter table club.vrw_shifts enable row level security;
alter table club.vrw_inschrijvingen enable row level security;
revoke all on club.vrw_tornooien, club.vrw_taken, club.vrw_shifts, club.vrw_inschrijvingen from public, anon, authenticated;

insert into club.vrw_taken (code, naam, omschrijving, vereist_rol, volgorde) values
  ('wl', 'Wedstrijdleider', 'Leidt de speeldag: aanmelden duo''s, planning, uitslagen in Elit. Verplicht aanwezig (Tennis en Padel Vlaanderen).', 'wedstrijdleider', 1),
  ('onthaal', 'Onthaal, ballen en uitslagen', 'Duo''s aanmelden bij aankomst, ballen uitdelen, uitslagen doorgeven aan de wedstrijdleider, planbord bijhouden.', null, 2),
  ('prijzen', 'Prijsuitreiking en foto', 'Prijzen klaarzetten, prijsuitreiking na elke finale, foto''s voor de communicatie (namen enkel met akkoord).', null, 3)
on conflict (code) do nothing;

-- 4. Hulpfuncties --------------------------------------------------------
create or replace function club.vrw_mag(p_speler integer) returns boolean
language sql stable security definer set search_path to '' as $$
  select club.heeft(p_speler, array['vrijwilliger','commissie','beheerder'])
$$;
create or replace function club.vrw_beheer(p_speler integer) returns boolean
language sql stable security definer set search_path to '' as $$
  select club.heeft(p_speler, array['commissie','beheerder'])
$$;
create or replace function club.vrw_bezet(p_shift bigint) returns integer
language sql stable security definer set search_path to '' as $$
  select count(*)::int from club.vrw_inschrijvingen where shift = p_shift and status = 'ingeschreven'
$$;
create or replace function club.vrw_shift_tekst(p_shift bigint) returns text
language sql stable security definer set search_path to '' as $$
  select k.naam || ' · ' ||
         (array['ma','di','wo','do','vr','za','zo'])[extract(isodow from s.start)::int] || ' ' ||
         to_char(s.start, 'FMDD/FMMM HH24"u"MI') || '–' || to_char(s.einde, 'HH24"u"MI') || ' · ' || t.naam
    from club.vrw_shifts s join club.vrw_taken k on k.code = s.taak join club.vrw_tornooien t on t.id = s.tornooi
   where s.id = p_shift
$$;
-- Melding aan alle beheerders en de wedstrijdleider van het tornooi (niet aan wie het zelf deed).
create or replace function club.vrw_meld_beheer(p_shift bigint, p_door integer, p_titel text, p_tekst text)
returns void language plpgsql security definer set search_path to '' as $$
declare r record;
begin
  for r in
    select distinct x.speler from (
      select speler_id as speler from club.rollen where rol = 'beheerder'
      union
      select t.wedstrijdleider from club.vrw_shifts s join club.vrw_tornooien t on t.id = s.tornooi where s.id = p_shift
    ) x where x.speler is not null and x.speler is distinct from p_door
  loop
    perform club.meld(r.speler, 'vrijwilliger', p_titel, p_tekst, 'vrijwilligers/#beheer');
  end loop;
exception when others then
  raise warning 'melding overgeslagen: %', sqlerrm;
end $$;
create or replace function club.vrw_voorbeeld() returns boolean
language sql stable set search_path to '' as $$
  select coalesce(current_setting('club.voorbeeld', true), '') <> ''
$$;

-- 5. Publieke functies -------------------------------------------------------
-- Alle tornooien met shifts, bezetting en namen (vrijwilliger, commissie, beheerder).
create or replace function public.club_vrw_data(p_token text)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare me int := club.sessie(p_token); nu timestamp := (now() at time zone 'Europe/Brussels');
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if not club.vrw_mag(me) then return jsonb_build_object('fout','enkel voor vrijwilligers en de commissie'); end if;
  return jsonb_build_object(
    'ik', me,
    'beheer', club.vrw_beheer(me),
    'wedstrijdleider', club.heeft(me, array['wedstrijdleider']),
    'voorbeeld', club.vrw_voorbeeld(),
    'termijn_dagen', 7,
    'taken', coalesce((select jsonb_agg(jsonb_build_object('code',k.code,'naam',k.naam,'omschrijving',k.omschrijving,'vereist_rol',k.vereist_rol) order by k.volgorde) from club.vrw_taken k), '[]'),
    'tornooien', coalesce((select jsonb_agg(jsonb_build_object(
        'id', t.id, 'naam', t.naam, 'van', t.eerste_dag, 'tot', t.laatste_dag,
        'wedstrijdleider', t.wedstrijdleider, 'wedstrijdleider_naam', club.naam(t.wedstrijdleider),
        'voorbij', t.laatste_dag < nu::date,
        'shifts', coalesce((select jsonb_agg(jsonb_build_object(
            'id', s.id, 'taak', s.taak, 'start', to_char(s.start,'YYYY-MM-DD"T"HH24:MI'), 'einde', to_char(s.einde,'YYYY-MM-DD"T"HH24:MI'),
            'aantal', s.aantal, 'opmerking', s.opmerking, 'bezet', club.vrw_bezet(s.id),
            'voorbij', s.einde < nu,
            'uitschrijven_tot', to_char(s.start - interval '7 days','YYYY-MM-DD"T"HH24:MI'),
            'mensen', coalesce((select jsonb_agg(jsonb_build_object(
                'speler', i.speler, 'naam', coalesce(club.naam(i.speler), 'Lid ' || i.speler), 'ik', i.speler = me,
                'opmerking', case when i.speler = me or club.vrw_beheer(me) then i.opmerking end,
                'vervanging', i.vervanging_gevraagd is not null,
                'vervanging_reden', case when i.speler = me or club.vrw_beheer(me) then i.vervanging_reden end,
                'toegewezen', i.ingeschreven_door is distinct from i.speler) order by i.ingeschreven_op)
              from club.vrw_inschrijvingen i where i.shift = s.id and i.status = 'ingeschreven'), '[]'))
            order by s.start, s.taak)
          from club.vrw_shifts s where s.tornooi = t.id), '[]'))
        order by t.eerste_dag)
      from club.vrw_tornooien t), '[]'));
end $$;

-- Zichzelf inschrijven op een shift.
create or replace function public.club_vrw_inschrijven(p_token text, p_shift bigint, p_opmerking text default null)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare me int := club.sessie(p_token); s club.vrw_shifts; k club.vrw_taken;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if club.vrw_voorbeeld() then return jsonb_build_object('fout','niet mogelijk in voorbeeldmodus'); end if;
  if not club.vrw_mag(me) then return jsonb_build_object('fout','enkel voor vrijwilligers en de commissie'); end if;
  select * into s from club.vrw_shifts where id = p_shift for update;
  if not found then return jsonb_build_object('fout','onbekende shift'); end if;
  select * into k from club.vrw_taken where code = s.taak;
  if s.start <= (now() at time zone 'Europe/Brussels') then return jsonb_build_object('fout','deze shift is al begonnen'); end if;
  if k.vereist_rol is not null and not club.heeft(me, array[k.vereist_rol]) then
    return jsonb_build_object('fout','deze shift vraagt de rol ' || k.vereist_rol); end if;
  if exists (select 1 from club.vrw_inschrijvingen where shift = p_shift and speler = me and status = 'ingeschreven') then
    return jsonb_build_object('fout','je staat al op deze shift'); end if;
  if club.vrw_bezet(p_shift) >= s.aantal then return jsonb_build_object('fout','deze shift is al volzet'); end if;
  if exists (select 1 from club.vrw_inschrijvingen i join club.vrw_shifts x on x.id = i.shift
              where i.speler = me and i.status = 'ingeschreven' and x.start < s.einde and x.einde > s.start) then
    return jsonb_build_object('fout','je staat op dat moment al op een andere shift'); end if;
  insert into club.vrw_inschrijvingen (shift, speler, opmerking, ingeschreven_door)
  values (p_shift, me, nullif(left(trim(coalesce(p_opmerking,'')), 300), ''), me);
  insert into club.logboek (door, actie, speler_id, detail) values (me, 'vrijwilliger ingeschreven', me, club.vrw_shift_tekst(p_shift));
  return jsonb_build_object('ok', true);
end $$;

-- Uitschrijven: tot 7 dagen vooraf. Melding aan beheerders en wedstrijdleider van het tornooi.
create or replace function public.club_vrw_uitschrijven(p_token text, p_shift bigint)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare me int := club.sessie(p_token); s club.vrw_shifts;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if club.vrw_voorbeeld() then return jsonb_build_object('fout','niet mogelijk in voorbeeldmodus'); end if;
  select * into s from club.vrw_shifts where id = p_shift;
  if not found then return jsonb_build_object('fout','onbekende shift'); end if;
  if not exists (select 1 from club.vrw_inschrijvingen where shift = p_shift and speler = me and status = 'ingeschreven') then
    return jsonb_build_object('fout','je staat niet op deze shift'); end if;
  if s.start - interval '7 days' < (now() at time zone 'Europe/Brussels') then
    return jsonb_build_object('fout','uitschrijven kan tot 7 dagen vooraf; vraag een vervanging'); end if;
  update club.vrw_inschrijvingen set status = 'afgemeld', afgemeld_op = now()
   where shift = p_shift and speler = me and status = 'ingeschreven';
  insert into club.logboek (door, actie, speler_id, detail) values (me, 'vrijwilliger uitgeschreven', me, club.vrw_shift_tekst(p_shift));
  perform club.vrw_meld_beheer(p_shift, me, 'Vrijwilliger uitgeschreven',
    coalesce(club.naam(me), 'Een vrijwilliger') || ' schreef zich uit: ' || club.vrw_shift_tekst(p_shift) || '.');
  return jsonb_build_object('ok', true);
end $$;

-- Vervanging vragen (binnen 7 dagen). De vrijwilliger blijft op de shift tot de commissie een vervanger vindt.
create or replace function public.club_vrw_vervanging(p_token text, p_shift bigint, p_reden text default null)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare me int := club.sessie(p_token);
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if club.vrw_voorbeeld() then return jsonb_build_object('fout','niet mogelijk in voorbeeldmodus'); end if;
  update club.vrw_inschrijvingen set vervanging_gevraagd = now(), vervanging_reden = nullif(left(trim(coalesce(p_reden,'')), 300), '')
   where shift = p_shift and speler = me and status = 'ingeschreven' and vervanging_gevraagd is null;
  if not found then return jsonb_build_object('fout','je staat niet op deze shift of vroeg al een vervanging'); end if;
  insert into club.logboek (door, actie, speler_id, detail) values (me, 'vrijwilliger vraagt vervanging', me, club.vrw_shift_tekst(p_shift));
  perform club.vrw_meld_beheer(p_shift, me, 'Vervanging gevraagd',
    coalesce(club.naam(me), 'Een vrijwilliger') || ' zoekt een vervanger: ' || club.vrw_shift_tekst(p_shift)
    || coalesce(' (' || nullif(trim(coalesce(p_reden,'')), '') || ')', '') || '.');
  return jsonb_build_object('ok', true);
end $$;

-- Leden zoeken om toe te wijzen (commissie, beheerder). Max. 10, vanaf 3 letters.
create or replace function public.club_vrw_zoek_lid(p_token text, p_zoek text)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare me int := club.sessie(p_token);
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if not club.vrw_beheer(me) then return jsonb_build_object('fout','enkel voor de commissie en beheerders'); end if;
  if length(trim(coalesce(p_zoek,''))) < 3 then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('speler', l.speler_id, 'naam', l.naam,
             'vrijwilliger', exists (select 1 from club.rollen r where r.speler_id = l.speler_id and r.rol = 'vrijwilliger'),
             'wedstrijdleider', exists (select 1 from club.rollen r where r.speler_id = l.speler_id and r.rol = 'wedstrijdleider')) order by l.naam)
    from (select * from club.v_lid where naam ilike '%' || trim(p_zoek) || '%' order by naam limit 10) l), '[]'::jsonb);
end $$;

-- Een lid toewijzen of verwijderen (commissie, beheerder). Het lid krijgt een melding.
create or replace function public.club_vrw_toewijzen(p_token text, p_shift bigint, p_speler integer, p_aan boolean)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare me int := club.sessie(p_token); s club.vrw_shifts; k club.vrw_taken;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if club.vrw_voorbeeld() then return jsonb_build_object('fout','niet mogelijk in voorbeeldmodus'); end if;
  if not club.vrw_beheer(me) then return jsonb_build_object('fout','enkel voor de commissie en beheerders'); end if;
  select * into s from club.vrw_shifts where id = p_shift for update;
  if not found then return jsonb_build_object('fout','onbekende shift'); end if;
  if not p_aan then
    update club.vrw_inschrijvingen set status = 'afgemeld', afgemeld_op = now()
     where shift = p_shift and speler = p_speler and status = 'ingeschreven';
    if not found then return jsonb_build_object('fout','dit lid staat niet op deze shift'); end if;
    insert into club.logboek (door, actie, speler_id, detail) values (me, 'vrijwilliger verwijderd', p_speler, club.vrw_shift_tekst(p_shift));
    if p_speler <> me then
      perform club.meld(p_speler, 'vrijwilliger', 'Shift geschrapt', 'De commissie haalde je van deze shift: ' || club.vrw_shift_tekst(p_shift) || '.', 'vrijwilligers/#mijn');
    end if;
    return jsonb_build_object('ok', true);
  end if;
  if not exists (select 1 from club.v_lid where speler_id = p_speler) then return jsonb_build_object('fout','enkel leden kunnen vrijwilliger zijn'); end if;
  select * into k from club.vrw_taken where code = s.taak;
  if k.vereist_rol is not null and not club.heeft(p_speler, array[k.vereist_rol]) then
    return jsonb_build_object('fout','dit lid heeft de rol ' || k.vereist_rol || ' niet'); end if;
  if exists (select 1 from club.vrw_inschrijvingen where shift = p_shift and speler = p_speler and status = 'ingeschreven') then
    return jsonb_build_object('fout','dit lid staat al op deze shift'); end if;
  if club.vrw_bezet(p_shift) >= s.aantal then return jsonb_build_object('fout','deze shift is al volzet'); end if;
  insert into club.vrw_inschrijvingen (shift, speler, ingeschreven_door) values (p_shift, p_speler, me);
  insert into club.logboek (door, actie, speler_id, detail) values (me, 'vrijwilliger toegewezen', p_speler, club.vrw_shift_tekst(p_shift));
  if p_speler <> me then
    perform club.meld(p_speler, 'vrijwilliger', 'Je staat op een shift', 'De commissie zette je op deze shift: ' || club.vrw_shift_tekst(p_shift) || '.', 'vrijwilligers/#mijn');
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- Vervanging afgehandeld: de vraag wissen (commissie, beheerder), bv. als de vrijwilliger toch kan.
create or replace function public.club_vrw_vervanging_wis(p_token text, p_shift bigint, p_speler integer)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare me int := club.sessie(p_token);
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if club.vrw_voorbeeld() then return jsonb_build_object('fout','niet mogelijk in voorbeeldmodus'); end if;
  if not club.vrw_beheer(me) then return jsonb_build_object('fout','enkel voor de commissie en beheerders'); end if;
  update club.vrw_inschrijvingen set vervanging_gevraagd = null, vervanging_reden = null
   where shift = p_shift and speler = p_speler and status = 'ingeschreven';
  insert into club.logboek (door, actie, speler_id, detail) values (me, 'vervanging afgehandeld', p_speler, club.vrw_shift_tekst(p_shift));
  return jsonb_build_object('ok', true);
end $$;

-- Shift toevoegen, wijzigen of schrappen (commissie, beheerder). Schrappen meldt het aan wie erop stond.
create or replace function public.club_vrw_shift(p_token text, p_id bigint, p_tornooi integer, p_taak text,
  p_start timestamp, p_einde timestamp, p_aantal integer default 1, p_opmerking text default null, p_schrappen boolean default false)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare me int := club.sessie(p_token); v_id bigint; r record; v_tekst text;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if club.vrw_voorbeeld() then return jsonb_build_object('fout','niet mogelijk in voorbeeldmodus'); end if;
  if not club.vrw_beheer(me) then return jsonb_build_object('fout','enkel voor de commissie en beheerders'); end if;
  if p_schrappen then
    v_tekst := club.vrw_shift_tekst(p_id);
    if v_tekst is null then return jsonb_build_object('fout','onbekende shift'); end if;
    for r in select speler from club.vrw_inschrijvingen where shift = p_id and status = 'ingeschreven' and speler <> me loop
      perform club.meld(r.speler, 'vrijwilliger', 'Shift geschrapt', 'Deze shift is geschrapt: ' || v_tekst || '.', 'vrijwilligers/#mijn');
    end loop;
    delete from club.vrw_shifts where id = p_id;
    insert into club.logboek (door, actie, speler_id, detail) values (me, 'shift geschrapt', me, v_tekst);
    return jsonb_build_object('ok', true);
  end if;
  if p_einde is null or p_start is null or p_einde <= p_start then return jsonb_build_object('fout','einduur moet na het startuur liggen'); end if;
  if not exists (select 1 from club.vrw_taken where code = p_taak) then return jsonb_build_object('fout','onbekende taak'); end if;
  if coalesce(p_aantal,1) not between 1 and 10 then return jsonb_build_object('fout','aantal tussen 1 en 10'); end if;
  if p_id is null then
    if not exists (select 1 from club.vrw_tornooien where id = p_tornooi) then return jsonb_build_object('fout','onbekend tornooi'); end if;
    insert into club.vrw_shifts (tornooi, taak, start, einde, aantal, opmerking, aangemaakt_door)
    values (p_tornooi, p_taak, p_start, p_einde, coalesce(p_aantal,1), nullif(trim(coalesce(p_opmerking,'')),''), me)
    returning id into v_id;
    insert into club.logboek (door, actie, speler_id, detail) values (me, 'shift toegevoegd', me, club.vrw_shift_tekst(v_id));
  else
    if coalesce(p_aantal,1) < club.vrw_bezet(p_id) then return jsonb_build_object('fout','er staan al meer mensen op deze shift'); end if;
    update club.vrw_shifts set taak = p_taak, start = p_start, einde = p_einde, aantal = coalesce(p_aantal,1),
           opmerking = nullif(trim(coalesce(p_opmerking,'')),'') where id = p_id returning id into v_id;
    if v_id is null then return jsonb_build_object('fout','onbekende shift'); end if;
    insert into club.logboek (door, actie, speler_id, detail) values (me, 'shift gewijzigd', me, club.vrw_shift_tekst(v_id));
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

-- Wedstrijdleider van een tornooi (ontvangt de meldingen) wijzigen (commissie, beheerder).
create or replace function public.club_vrw_tornooi_wl(p_token text, p_tornooi integer, p_speler integer)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare me int := club.sessie(p_token);
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if club.vrw_voorbeeld() then return jsonb_build_object('fout','niet mogelijk in voorbeeldmodus'); end if;
  if not club.vrw_beheer(me) then return jsonb_build_object('fout','enkel voor de commissie en beheerders'); end if;
  if p_speler is not null and not club.heeft(p_speler, array['wedstrijdleider']) then
    return jsonb_build_object('fout','dit lid heeft de rol wedstrijdleider niet'); end if;
  update club.vrw_tornooien set wedstrijdleider = p_speler where id = p_tornooi;
  if not found then return jsonb_build_object('fout','onbekend tornooi'); end if;
  insert into club.logboek (door, actie, speler_id, detail)
  values (me, 'wedstrijdleider tornooi', p_speler, (select naam from club.vrw_tornooien where id = p_tornooi));
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public.club_vrw_data(text), public.club_vrw_inschrijven(text,bigint,text), public.club_vrw_uitschrijven(text,bigint),
  public.club_vrw_vervanging(text,bigint,text), public.club_vrw_zoek_lid(text,text), public.club_vrw_toewijzen(text,bigint,integer,boolean),
  public.club_vrw_vervanging_wis(text,bigint,integer),
  public.club_vrw_shift(text,bigint,integer,text,timestamp,timestamp,integer,text,boolean), public.club_vrw_tornooi_wl(text,integer,integer)
  from public, anon, authenticated;
grant execute on function public.club_vrw_data(text), public.club_vrw_inschrijven(text,bigint,text), public.club_vrw_uitschrijven(text,bigint),
  public.club_vrw_vervanging(text,bigint,text), public.club_vrw_zoek_lid(text,text), public.club_vrw_toewijzen(text,bigint,integer,boolean),
  public.club_vrw_vervanging_wis(text,bigint,integer),
  public.club_vrw_shift(text,bigint,integer,text,timestamp,timestamp,integer,text,boolean), public.club_vrw_tornooi_wl(text,integer,integer)
  to anon, authenticated;
revoke all on function club.vrw_mag(integer), club.vrw_beheer(integer), club.vrw_bezet(bigint), club.vrw_shift_tekst(bigint),
  club.vrw_meld_beheer(bigint,integer,text,text), club.vrw_voorbeeld() from public, anon, authenticated;

-- 6. MyBTC: eigen shifts, open shifts en gevraagde vervangingen ----------------
do $do$
declare d text := pg_get_functiondef('public.club_mijn_week(text,integer)'::regprocedure);
        m text := E'\n  ) q), ''[]''::jsonb));';
        extra text := $x$
    union all
    select jsonb_build_object('soort','vrijwilliger', 'wanneer', to_char(s.start,'YYYY-MM-DD"T"HH24:MI'),
      'titel', k.naam || ' · ' || t.naam,
      'detail', to_char(s.start,'HH24"u"MI') || '–' || to_char(s.einde,'HH24"u"MI') || case when i.vervanging_gevraagd is not null then ' · vervanging gevraagd' else '' end,
      'actie', null, 'url', 'vrijwilligers/#mijn') x
    from club.vrw_inschrijvingen i join club.vrw_shifts s on s.id = i.shift join club.vrw_taken k on k.code = s.taak join club.vrw_tornooien t on t.id = s.tornooi
    where i.speler = me and i.status = 'ingeschreven' and s.einde >= nu and s.start < tot
    union all
    select jsonb_build_object('soort','vrijwilliger', 'wanneer', null,
      'titel', count(*) || case when count(*) = 1 then ' shift nog open' else ' shifts nog open' end,
      'detail', 'Tornooien de komende ' || least(greatest(coalesce(p_dagen, 7), 1), 31) || ' dagen',
      'actie', case when club.heeft(me, array['commissie','beheerder']) then 'Vrijwilligers zoeken' else 'Inschrijven' end,
      'url', case when club.heeft(me, array['commissie','beheerder']) then 'vrijwilligers/#beheer' else 'vrijwilligers/' end) x
    from club.vrw_shifts s join club.vrw_taken k on k.code = s.taak
    where club.heeft(me, array['vrijwilliger','commissie','beheerder']) and s.start >= nu and s.start < tot
      and club.vrw_bezet(s.id) < s.aantal
      and (k.vereist_rol is null or club.heeft(me, array[k.vereist_rol]) or club.heeft(me, array['commissie','beheerder']))
    having count(*) > 0
    union all
    select jsonb_build_object('soort','vrijwilliger', 'wanneer', to_char(s.start,'YYYY-MM-DD"T"HH24:MI'),
      'titel', 'Vervanging gevraagd: ' || k.naam,
      'detail', coalesce(club.naam(i.speler), 'Vrijwilliger') || ' · ' || t.naam,
      'actie', 'Vervanger zoeken', 'url', 'vrijwilligers/#beheer') x
    from club.vrw_inschrijvingen i join club.vrw_shifts s on s.id = i.shift join club.vrw_taken k on k.code = s.taak join club.vrw_tornooien t on t.id = s.tornooi
    where club.heeft(me, array['commissie','beheerder']) and i.status = 'ingeschreven' and i.vervanging_gevraagd is not null and s.einde >= nu$x$;
begin
  if position('vrw_' in d) > 0 then return; end if;
  if position(m in d) = 0 then raise exception 'club_mijn_week: verwachte slotregel niet gevonden'; end if;
  execute replace(d, m, extra || m);
end $do$;

-- 7. Agenda (.ics): eigen shifts ------------------------------------------------
do $do$
declare d text := pg_get_functiondef('club.agenda_ics(text)'::regprocedure);
        m text := E'\n  ) x;';
        extra text := $x$
    union all
    select concat_ws(E'\r\n', 'BEGIN:VEVENT', 'UID:vrw-' || s.id || '-' || me || '@btc-padel', 'DTSTAMP:' || club.ics_tijd(now()),
      'DTSTART:' || club.ics_tijd(s.start at time zone 'Europe/Brussels'), 'DTEND:' || club.ics_tijd(s.einde at time zone 'Europe/Brussels'),
      'SUMMARY:' || club.ics_tekst('Vrijwilliger: ' || k.naam),
      'LOCATION:BTC Wemmel',
      'DESCRIPTION:' || club.ics_tekst(t.naam || E'\nUitschrijven kan tot 7 dagen vooraf in de app Mijn BTC Padel.'),
      'STATUS:CONFIRMED', 'END:VEVENT')
    from club.vrw_inschrijvingen i join club.vrw_shifts s on s.id = i.shift join club.vrw_taken k on k.code = s.taak join club.vrw_tornooien t on t.id = s.tornooi
    where i.speler = me and i.status = 'ingeschreven' and (s.start at time zone 'Europe/Brussels') between van and tot$x$;
begin
  if position('vrw_' in d) > 0 then return; end if;
  if position(m in d) = 0 then raise exception 'agenda_ics: verwachte slotregel niet gevonden'; end if;
  execute replace(d, m, extra || m);
end $do$;

-- 8. Startgegevens 2027 (vaste planning in Elit, 14–15/12/2026) -------------------
-- Wedstrijdleider van elk tornooi (ontvangt de meldingen): Chris Meert (1330742), te wijzigen in de app.
insert into club.vrw_tornooien (naam, eerste_dag, laatste_dag, wedstrijdleider)
select v.naam, v.van, v.tot, 1330742 from (values
  ('BTC Padel Tour - W13', date '2027-04-02', date '2027-04-04'),
  ('BTC Padel Tour - W17', date '2027-04-30', date '2027-05-02'),
  ('BTC Padel Tour - W18', date '2027-05-07', date '2027-05-09'),
  ('BTC Padel Tour - W22', date '2027-06-04', date '2027-06-06'),
  ('BTC Padel Tour - W24', date '2027-06-18', date '2027-06-20'),
  ('BTC Padel Tour - KOTK', date '2027-08-16', date '2027-08-22')) v(naam, van, tot)
where not exists (select 1 from club.vrw_tornooien x where x.naam = v.naam);

insert into club.vrw_shifts (tornooi, taak, start, einde, opmerking)
select t.id, v.taak, v.van::timestamp, v.tot::timestamp, v.opm
from (values
  -- W13: vr poules G200 (17u00) + G400 (19u30) · zo ½ en finales
  ('BTC Padel Tour - W13','wl','2027-04-02 16:30','2027-04-02 22:00','Poules G200 en G400'),
  ('BTC Padel Tour - W13','onthaal','2027-04-02 16:30','2027-04-02 22:00','Poules G200 en G400'),
  ('BTC Padel Tour - W13','wl','2027-04-04 12:30','2027-04-04 15:30','½ en finales'),
  ('BTC Padel Tour - W13','onthaal','2027-04-04 12:30','2027-04-04 15:30','½ en finales'),
  ('BTC Padel Tour - W13','prijzen','2027-04-04 13:30','2027-04-04 15:30','Finales 14u00'),
  -- W17: vr G100 · za G300 (12u00), G700 (15u00), G500 (19u00) · zo eindrondes
  ('BTC Padel Tour - W17','wl','2027-04-30 17:30','2027-04-30 20:30','Poules G100'),
  ('BTC Padel Tour - W17','onthaal','2027-04-30 17:30','2027-04-30 20:30','Poules G100'),
  ('BTC Padel Tour - W17','wl','2027-05-01 11:30','2027-05-01 16:30','Poules G300 en G700'),
  ('BTC Padel Tour - W17','onthaal','2027-05-01 11:30','2027-05-01 16:30','Poules G300 en G700'),
  ('BTC Padel Tour - W17','wl','2027-05-01 16:30','2027-05-01 21:30','Poules G700 en G500'),
  ('BTC Padel Tour - W17','onthaal','2027-05-01 16:30','2027-05-01 21:30','Poules G700 en G500'),
  ('BTC Padel Tour - W17','wl','2027-05-02 10:00','2027-05-02 16:30','½ en finales G100, G300, G500, G700'),
  ('BTC Padel Tour - W17','onthaal','2027-05-02 10:00','2027-05-02 13:00','G100, G300, G500'),
  ('BTC Padel Tour - W17','onthaal','2027-05-02 13:00','2027-05-02 16:30','G500, G700'),
  ('BTC Padel Tour - W17','prijzen','2027-05-02 11:00','2027-05-02 16:30','Finales 11u30–16u00'),
  -- W18: vr H300 (17u00) + H200 (19u30) · zo ½ en finales
  ('BTC Padel Tour - W18','wl','2027-05-07 16:30','2027-05-07 22:00','Poules H300 en H200'),
  ('BTC Padel Tour - W18','onthaal','2027-05-07 16:30','2027-05-07 22:00','Poules H300 en H200'),
  ('BTC Padel Tour - W18','wl','2027-05-09 12:30','2027-05-09 15:30','½ en finales'),
  ('BTC Padel Tour - W18','onthaal','2027-05-09 12:30','2027-05-09 15:30','½ en finales'),
  ('BTC Padel Tour - W18','prijzen','2027-05-09 13:30','2027-05-09 15:30','Finales 14u00'),
  -- W22: H100
  ('BTC Padel Tour - W22','wl','2027-06-04 17:30','2027-06-04 20:30','Poules H100'),
  ('BTC Padel Tour - W22','onthaal','2027-06-04 17:30','2027-06-04 20:30','Poules H100'),
  ('BTC Padel Tour - W22','wl','2027-06-06 12:30','2027-06-06 15:30','½ en finale H100'),
  ('BTC Padel Tour - W22','onthaal','2027-06-06 12:30','2027-06-06 15:30','½ en finale H100'),
  ('BTC Padel Tour - W22','prijzen','2027-06-06 13:30','2027-06-06 15:30','Finale 14u00'),
  -- W24: D300
  ('BTC Padel Tour - W24','wl','2027-06-18 17:30','2027-06-18 20:30','Poules D300'),
  ('BTC Padel Tour - W24','onthaal','2027-06-18 17:30','2027-06-18 20:30','Poules D300'),
  ('BTC Padel Tour - W24','wl','2027-06-20 12:30','2027-06-20 15:30','½ en finale D300'),
  ('BTC Padel Tour - W24','onthaal','2027-06-20 12:30','2027-06-20 15:30','½ en finale D300'),
  ('BTC Padel Tour - W24','prijzen','2027-06-20 13:30','2027-06-20 15:30','Finale 14u00'),
  -- Weektornooi (KOTK): ma–vr pouleavonden, za poules dames, zo eindrondes
  ('BTC Padel Tour - KOTK','wl','2027-08-16 17:30','2027-08-16 20:30','Poules Open 700'),
  ('BTC Padel Tour - KOTK','onthaal','2027-08-16 17:30','2027-08-16 20:30','Poules Open 700'),
  ('BTC Padel Tour - KOTK','wl','2027-08-17 17:30','2027-08-17 20:30','Poules H500'),
  ('BTC Padel Tour - KOTK','onthaal','2027-08-17 17:30','2027-08-17 20:30','Poules H500'),
  ('BTC Padel Tour - KOTK','wl','2027-08-18 17:30','2027-08-18 20:30','Poules H400'),
  ('BTC Padel Tour - KOTK','onthaal','2027-08-18 17:30','2027-08-18 20:30','Poules H400'),
  ('BTC Padel Tour - KOTK','wl','2027-08-19 17:30','2027-08-19 20:30','Poules H300'),
  ('BTC Padel Tour - KOTK','onthaal','2027-08-19 17:30','2027-08-19 20:30','Poules H300'),
  ('BTC Padel Tour - KOTK','wl','2027-08-20 17:30','2027-08-20 20:30','Poules D400'),
  ('BTC Padel Tour - KOTK','onthaal','2027-08-20 17:30','2027-08-20 20:30','Poules D400'),
  ('BTC Padel Tour - KOTK','wl','2027-08-21 09:30','2027-08-21 15:30','Poules D50 en D100'),
  ('BTC Padel Tour - KOTK','wl','2027-08-21 15:30','2027-08-21 21:30','Poules D200 en D300'),
  ('BTC Padel Tour - KOTK','onthaal','2027-08-21 09:30','2027-08-21 13:30','Poules D50 en D100'),
  ('BTC Padel Tour - KOTK','onthaal','2027-08-21 13:30','2027-08-21 17:30','Poules D100 en D200'),
  ('BTC Padel Tour - KOTK','onthaal','2027-08-21 17:30','2027-08-21 21:30','Poules D200 en D300'),
  ('BTC Padel Tour - KOTK','wl','2027-08-22 09:00','2027-08-22 14:00','½ en finales D50–D400, H300'),
  ('BTC Padel Tour - KOTK','wl','2027-08-22 14:00','2027-08-22 19:30','½ en finales H400, H500, Open 700'),
  ('BTC Padel Tour - KOTK','onthaal','2027-08-22 09:00','2027-08-22 14:00','½ en finales voormiddag'),
  ('BTC Padel Tour - KOTK','onthaal','2027-08-22 14:00','2027-08-22 19:30','½ en finales namiddag'),
  ('BTC Padel Tour - KOTK','prijzen','2027-08-22 10:00','2027-08-22 14:30','Finales dames en H300'),
  ('BTC Padel Tour - KOTK','prijzen','2027-08-22 14:30','2027-08-22 19:30','Finales H400, H500, Open 700')
) v(tornooi, taak, van, tot, opm)
join club.vrw_tornooien t on t.naam = v.tornooi
where not exists (select 1 from club.vrw_shifts x where x.tornooi = t.id and x.taak = v.taak and x.start = v.van::timestamp);

commit;
