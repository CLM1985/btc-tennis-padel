-- =====================================================================
-- Clublogin – Beheer → Ledenlijst (19/12/2026, beslissing CLM)
-- Doel: één overzicht van alle leden die toegang hebben tot de app (club.v_lid), met hun
-- klassement in tennis (enkel en dubbel) en padel, en of ze al een account hebben.
-- Enkel lezen, enkel voor beheerders. Er wordt niets gewijzigd aan bestaande gegevens.
-- Bron: public.leden (scraper Tennis en Padel Vlaanderen); geen contactgegevens, geen geboortejaar.
-- Minderjarigen staan in de lijst zoals andere leden (B3: binnen de clublogin).
-- Geen export: de lijst blijft in de app.
-- 24/12/2026: speelsterkte padel erbij (public.padelstats_sterkte, bron padelstats.be); leeg voor wie er geen heeft.
-- =====================================================================

create or replace function public.club_beheer_ledenlijst(p_token text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare me int := club.sessie(p_token);
begin
  if me is null or not club.heeft(me, array['beheerder']) then return jsonb_build_object('fout','enkel voor beheerders'); end if;
  -- v_lid en de kapiteins één keer berekenen (v_kapiteins per rij opvragen is te traag)
  return (
    with lid as materialized (select * from club.v_lid),
         kap as materialized (select distinct speler_id from club.v_kapiteins where speler_id is not null),
         rol as materialized (select speler_id, jsonb_agg(rol order by rol) rollen from club.rollen group by 1),
         act as materialized (select speler_id, max(dag) dag from club.gebruik group by 1)
    select jsonb_build_object(
      'lidjaar', club.huidig_lidjaar(),
      'bijgewerkt', max(l.bijgewerkt),
      'sterkte_bijgewerkt', max(ps.bijgewerkt),
      'leden', coalesce(jsonb_agg(jsonb_build_object(
               'id', v.speler_id, 'naam', v.naam, 'geslacht', v.geslacht, 'jaar', v.jaar,
               'padel', l.padel, 'padel_niveau', l.padel_niveau,
               'sterkte', ps.speelsterkte,
               'enkel', l.tennis_enkel, 'enkel_punten', l.tennis_enkel_punten,
               'dubbel', l.tennis_dubbel, 'dubbel_punten', l.tennis_dubbel_punten,
               'account', a.speler_id is not null,
               'code', t.speler_id is not null,
               'rollen', coalesce(r.rollen, '[]'::jsonb),
               'kapitein', k.speler_id is not null,
               'actief', g.dag)
             order by v.naam, v.speler_id), '[]'::jsonb))
      from lid v
      join public.leden l on l.speler_id = v.speler_id and l.jaar = v.jaar
      left join public.padelstats_sterkte ps on ps.speler_id = v.speler_id
      left join club.accounts a on a.speler_id = v.speler_id
      left join club.toegang t on t.speler_id = v.speler_id
      left join rol r on r.speler_id = v.speler_id
      left join kap k on k.speler_id = v.speler_id
      left join act g on g.speler_id = v.speler_id);
end $$;

revoke all on function public.club_beheer_ledenlijst(text) from public;
grant execute on function public.club_beheer_ledenlijst(text) to anon, authenticated;

-- menu (zichtbaarheid): nieuw tabblad Beheer → Ledenlijst, enkel beheerder, vast (niet open te zetten voor andere rollen)
insert into club.menu (sleutel, ouder, naam, volgorde, toegelaten, vrijgegeven, vast)
values ('beheer.ledenlijst', 'beheer', 'Ledenlijst', 8, array['beheerder'], true, true)
on conflict (sleutel) do nothing;
insert into club.menu_rol (sleutel, rol, zichtbaar) values ('beheer.ledenlijst', 'beheerder', true)
on conflict do nothing;

-- Terugdraaien:
--   drop function public.club_beheer_ledenlijst(text);
--   delete from club.menu_rol where sleutel = 'beheer.ledenlijst';
--   delete from club.menu where sleutel = 'beheer.ledenlijst';
