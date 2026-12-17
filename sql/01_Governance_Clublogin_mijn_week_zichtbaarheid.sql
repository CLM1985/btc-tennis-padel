-- =====================================================================================================
-- 01_Governance_Clublogin_mijn_week_zichtbaarheid.sql                        BTC Wemmel padelcommissie
-- (CLM, 17/12/2026) MyBTC ("komende week") toont enkel items van onderdelen die het lid in het menu ziet.
-- Aanleiding: in de voorbeeldweergave "lid" toonde MyBTC ladder- en uitrolitems, hoewel de ladder offline staat
-- en Uitrol enkel voor commissie/communicatie/beheerder is. Een lid in een ladderploeg zou ze ook zien, en de
-- link brengt hem dan op "Nog niet beschikbaar".
-- 1. club_mijn_week: filter per soort op club.menu_zichtbaar(me)
--      interclub → interclub · les → lessen · ladder → ladder.mijn · vrijwilliger → vrijwilligers
--      uitrol → uitrol · commissie → commissie
-- 2. club.menu_zichtbaar: in de voorbeeldweergave ziet een beheerder geen onderdelen die (nog) niet vrijgegeven
--    zijn, zodat het voorbeeld toont wat het lid echt ziet. Buiten het voorbeeld verandert er niets.
-- Geen wijziging aan tabellen of gegevens. Mag meermaals uitgevoerd worden.
-- =====================================================================================================

-- ------------------------------------------------------------------ 2. voorbeeld = echt
create or replace function club.menu_zichtbaar(p_speler integer)
 returns text[] language plpgsql stable security definer set search_path to ''
as $function$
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
       and ((h.vrijgegeven and z.vrijgegeven) or (echt_beheerder and (not vb or z.sleutel = 'instellingen.voorbeeld')))
     order by z.sleutel);
end $function$;

-- ------------------------------------------------------------------ 1. MyBTC volgt het menu
create or replace function public.club_mijn_week(p_token text, p_dagen integer default 7)
 returns jsonb language plpgsql stable security definer set search_path to ''
as $function$
declare me int := club.sessie(p_token); nu timestamp := (now() at time zone 'Europe/Brussels'); tot timestamp; zicht text[];
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  zicht := club.menu_zichtbaar(me);
  tot := nu + make_interval(days => least(greatest(coalesce(p_dagen, 7), 1), 31));
  return jsonb_build_object('items', coalesce((select jsonb_agg(x order by (x->>'actie') is null, x->>'wanneer' nulls first) from (
    select jsonb_build_object('soort','interclub', 'wanneer', to_char(o.datum,'YYYY-MM-DD"T"HH24:MI'),
      'titel', club.ploeg_kort(o.ploeg) || case when o.thuis_uit = 'thuis' then ' – ' else ' @ ' end || o.tegenstander,
      'detail', concat_ws(' · ', case when o.thuis_uit <> 'thuis' then 'Uit' end, o.ronde),
      'thuis', o.thuis_uit = 'thuis',
      'actie', case when club.heeft(me, array['kapitein']) and exists (select 1 from club.v_kapiteins k where k.ploeg_id = o.ploeg_id and k.speler_id = me) then 'Opstelling maken' end,
      'url', case when club.heeft(me, array['kapitein']) and exists (select 1 from club.v_kapiteins k where k.ploeg_id = o.ploeg_id and k.speler_id = me) then 'opstellingsplanner/' else 'interclub/#kalender' end) x
    from public.v_onze_wedstrijden o
    where o.sport = 'Padel' and not o.gespeeld and o.datum >= nu and o.datum < tot
      and (exists (select 1 from public.interclub_spelers s where s.ploeg_id = o.ploeg_id and s.speler_id = me)
           or (club.heeft(me, array['kapitein']) and exists (select 1 from club.v_kapiteins k where k.ploeg_id = o.ploeg_id and k.speler_id = me)))
    union all
    select jsonb_build_object('soort','les', 'wanneer', to_char(m.start,'YYYY-MM-DD"T"HH24:MI'),
      'titel', case m.soort when 'groep' then 'Groepsles' else 'Individuele les' end || ' · ' || m.duur || ' min',
      'detail', concat_ws(' · ', 'met ' || club.naam(m.trainer),
                  case when i.status = 'wachtlijst' then 'wachtlijst' when m.status = 'bevestigd' then 'bevestigd' else 'nog niet bevestigd' end,
                  case when m.terrein is not null then 'terrein ' || m.terrein end),
      'actie', case when i.status = 'ingeschreven' and i.voorschot = 'te betalen' then 'Voorschot betalen' end,
      'url', 'lessen/#mijn') x
    from club.les_inschrijvingen i join club.les_momenten m on m.id = i.moment
    where i.speler = me and i.status in ('ingeschreven','wachtlijst') and m.status <> 'gesloten' and m.start >= nu and m.start < tot
    union all
    select jsonb_build_object('soort','les', 'wanneer', to_char(m.start,'YYYY-MM-DD"T"HH24:MI'),
      'titel', 'Je geeft ' || case m.soort when 'groep' then 'een groepsles' else 'een individuele les' end || ' · ' || m.duur || ' min',
      'detail', concat_ws(' · ', club.les_bezet(m.id) || '/' || m.plaatsen || ' ingeschreven',
                  case m.status when 'bevestigd' then 'bevestigd' when 'voorgesteld' then 'wacht op terrein' when 'aangevraagd' then 'wacht op goedkeuring' else 'open' end),
      'actie', case when m.status = 'voorgesteld' then 'Terrein gereserveerd melden'
                    when m.status = 'open' and club.les_bezet(m.id) >= m.plaatsen then 'Les bevestigen' end,
      'url', 'lessen/#trainer') x
    from club.les_momenten m
    where m.trainer = me and club.heeft(me, array['trainer']) and m.status <> 'gesloten' and m.start >= nu and m.start < tot
    union all
    select jsonb_build_object('soort','les', 'wanneer', null, 'titel', count(*) || case when count(*) = 1 then ' aanvraag' else ' aanvragen' end || ' voor een privéles',
      'detail', 'Spreek een moment af of wijs af', 'actie', 'Aanvragen behandelen', 'url', 'lessen/#trainer') x
    from club.les_aanvragen a where a.trainer = me and club.heeft(me, array['trainer']) and a.status = 'open'
    having count(*) > 0
    union all
    select jsonb_build_object('soort','les', 'wanneer', null,
      'titel', count(distinct coalesce(gm.reeks, -gm.id)) || case when count(distinct coalesce(gm.reeks, -gm.id)) = 1 then ' voorstel' else ' voorstellen' end || ' voor een groepsles',
      'detail', 'Wacht op goedkeuring door de hoofdcoach', 'actie', 'Voorstellen beoordelen', 'url', 'lessen/#opvolgen') x
    from club.les_momenten gm where club.heeft(me, array['hoofdcoach']) and gm.status = 'aangevraagd' and gm.soort = 'groep' and gm.start > nu
    having count(*) > 0
    union all
    select jsonb_build_object('soort','commissie', 'wanneer', to_char(a.deadline,'YYYY-MM-DD'),
      'titel', a.omschrijving,
      'detail', concat_ws(' · ', v.code || coalesce(' · punt ' || a.punt_nr, ''), case when a.status = 'bij_rvb' then 'bij de RvB' end,
                               case when a.deadline < nu::date then 'te laat' end),
      'actie', case when a.deadline < nu::date then 'Actie opvolgen' end,
      'url', 'commissie/#acties') x
    from club.comm_acties a join club.comm_vergaderingen v on v.id = a.vergadering
    where club.heeft(me, array['commissie']) and a.eigenaar = me and a.status in ('open','bij_rvb')
      and (a.deadline is null or a.deadline < tot::date)
    union all
    select jsonb_build_object('soort','commissie', 'wanneer', null,
      'titel', 'Verslag ' || v.code || ' van ' || to_char(v.datum,'DD/MM'),
      'detail', 'Lees het verslag na en bevestig het', 'actie', 'Verslag bevestigen', 'url', 'commissie/#v' || v.id) x
    from club.comm_vergaderingen v
    where club.heeft(me, array['commissie']) and v.status = 'ter_bevestiging'
      and not exists (select 1 from club.comm_bevestigingen b where b.vergadering = v.id and b.speler = me and b.akkoord)
    union all
    select jsonb_build_object('soort','ladder',
      'wanneer', case when w.gepland_op is not null then to_char(w.gepland_op at time zone 'Europe/Brussels','YYYY-MM-DD"T"HH24:MI') end,
      'titel', 'Ladder: tegen ' || ladder.naam(t.speler1_id) || ' & ' || ladder.naam(t.speler2_id),
      'detail', l.naam,
      'actie', case
        when w.status = 'gekoppeld' then 'Speeldatum afspreken'
        when w.status = 'voorgesteld' and w.voorgesteld_door is distinct from p.id then 'Voorgestelde datum bevestigen'
        when w.status = 'gespeeld' and w.bevestiging = 'wacht' and w.ingevoerd_ploeg is distinct from p.id then 'Uitslag bevestigen'
        when w.status = 'gepland' and w.gepland_op < now() then 'Uitslag invoeren' end,
      'url', 'ladder-inschrijving/app.html') x
    from ladder.ploegen p
    join ladder.ladders l on l.id = p.ladder_id and l.actief
    join ladder.wedstrijden w on p.id in (w.ploeg_a, w.ploeg_b)
    join ladder.ploegen t on t.id = case when w.ploeg_a = p.id then w.ploeg_b else w.ploeg_a end
    where me in (p.speler1_id, p.speler2_id)
      and (   w.status = 'gekoppeld'
           or (w.status = 'voorgesteld' and (w.voorgesteld_door is distinct from p.id or w.gepland_op < now() + make_interval(days => least(greatest(coalesce(p_dagen, 7), 1), 31))))
           or (w.status = 'gepland' and w.gepland_op < now() + make_interval(days => least(greatest(coalesce(p_dagen, 7), 1), 31)))
           or (w.status = 'gespeeld' and w.bevestiging = 'wacht' and w.ingevoerd_ploeg is distinct from p.id))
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
    where club.heeft(me, array['commissie','beheerder']) and i.status = 'ingeschreven' and i.vervanging_gevraagd is not null and s.einde >= nu
    union all
    select jsonb_build_object('soort','uitrol', 'wanneer', coalesce(it->>'eind', it->>'start'),
      'titel', it->>'naam',
      'detail', concat_ws(' · ', 'Uitrol clubapp', case when coalesce(it->>'eind', it->>'start')::date < nu::date then 'te laat' end),
      'actie', case when coalesce(it->>'eind', it->>'start')::date <= nu::date then 'Afwerken' end,
      'url', 'uitrol/') x
    from club.uitrol u, jsonb_array_elements(u.data->'items') it
    where u.id and (it->>'lid')::int = me and not coalesce((it->>'af')::boolean, false)
      and coalesce(it->>'eind', it->>'start')::date < tot::date
  ) q
  -- enkel onderdelen die het lid in het menu ziet (17/12/2026)
  where case q.x->>'soort'
          when 'interclub'    then 'interclub'     = any (zicht)
          when 'les'          then 'lessen'        = any (zicht)
          when 'ladder'       then 'ladder.mijn'   = any (zicht)
          when 'vrijwilliger' then 'vrijwilligers' = any (zicht)
          when 'uitrol'       then 'uitrol'        = any (zicht)
          when 'commissie'    then 'commissie'     = any (zicht)
          else true end), '[]'::jsonb));
end $function$;

-- terugdraaien: de vorige versies van club_mijn_week en club.menu_zichtbaar opnieuw uitvoeren
-- (laatste versie club_mijn_week: 01_Governance_Clublogin_mijn_week_kort.sql / _rol.sql; menu_zichtbaar: 01_Governance_Clublogin_zichtbaarheid.sql)
