-- =====================================================================
-- Clublogin – Zichtbaarheid v2 (2/12/2026): vrijgave per submenu + datum van vrijgave
-- Bouwt verder op 01_Governance_Clublogin_zichtbaarheid.sql (migratie club_zichtbaarheid_per_rol).
-- - "Vrijgegeven" kan nu ook per submenu (bv. Interclub › Inschrijven open, Kalender nog dicht).
--   Een submenu is enkel zichtbaar als het zelf EN zijn hoofdmenu vrijgegeven zijn (beheerders zien alles).
-- - vrijgegeven_op: wanneer iets (opnieuw) vrijgegeven werd. club_menu geeft de sleutels terug die
--   minder dan 14 dagen vrijgegeven zijn, voor het label "Nieuw" op de startpagina.
-- Terugdraaien: onderaan.
-- =====================================================================

alter table club.menu add column if not exists vrijgegeven_op timestamptz;

create or replace function club.menu_zichtbaar(p_speler int)
returns text[] language plpgsql stable security definer set search_path = '' as $$
declare
  rollen text[] := club.menu_rollen(p_speler);
  echt_beheerder boolean := exists (select 1 from club.rollen where speler_id = p_speler and rol = 'beheerder');
  vb boolean := coalesce(current_setting('club.voorbeeld', true), '') <> '';
begin
  return array(
    with zicht as (
      select m.sleutel, m.ouder, m.vrijgegeven,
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
       and ((h.vrijgegeven and z.vrijgegeven) or echt_beheerder)
     order by z.sleutel);
end $$;

create or replace function public.club_menu(p_token text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare me int := club.sessie(p_token);
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  return jsonb_build_object(
    'zichtbaar', to_jsonb(club.menu_zichtbaar(me)),
    'alle', coalesce((select jsonb_agg(sleutel) from club.menu), '[]'::jsonb),
    'nieuw', coalesce((select jsonb_agg(sleutel) from club.menu
                        where vrijgegeven and vrijgegeven_op > now() - interval '14 days'), '[]'::jsonb));
end $$;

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
        'sleutel', m.sleutel, 'ouder', m.ouder, 'naam', m.naam, 'vrijgegeven', m.vrijgegeven,
        'vrijgegeven_op', m.vrijgegeven_op, 'vast', m.vast, 'toegelaten', to_jsonb(m.toegelaten),
        'aan', coalesce((select jsonb_agg(mr.rol) from club.menu_rol mr where mr.sleutel = m.sleutel and mr.zichtbaar), '[]'::jsonb))
        order by coalesce(h.volgorde, m.volgorde), m.ouder nulls first, m.volgorde)
      from club.menu m left join club.menu h on h.sleutel = m.ouder), '[]'::jsonb));
end $$;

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
    update club.menu set vrijgegeven = p_aan,
           vrijgegeven_op = case when p_aan and not m.vrijgegeven then now() else vrijgegeven_op end
     where sleutel = p_sleutel;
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

-- TERUGDRAAIEN: de functies uit 01_Governance_Clublogin_zichtbaarheid.sql opnieuw uitvoeren en
-- alter table club.menu drop column vrijgegeven_op;
