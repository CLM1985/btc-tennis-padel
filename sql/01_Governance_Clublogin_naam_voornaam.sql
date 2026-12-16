-- =====================================================================================================
-- 01_Governance_Clublogin_naam_voornaam.sql                                  BTC Wemmel padelcommissie
-- (CLM, 16/12/2026) De eigen naam bovenaan elke pagina als "Voornaam Achternaam".
-- Tennis Vlaanderen levert "Achternaam Voornaam" (bv. "De Neef Sandy"); het laatste woord is de voornaam.
-- Enkel de weergave in club_mij verandert. public.leden, club.naam() en sorteringen blijven ongewijzigd.
-- Beperking: bij een dubbele voornaam zonder koppelteken (bv. "Peeters Jan Willem") komt enkel het laatste woord vooraan.
-- Mag meermaals uitgevoerd worden.
-- =====================================================================================================
create or replace function club.voornaam_eerst(p text) returns text
language sql immutable set search_path = '' as $$
  select case when array_length(w, 1) >= 2
              then w[array_length(w, 1)] || ' ' || array_to_string(w[1:array_length(w, 1) - 1], ' ')
              else btrim(coalesce(p, '')) end
    from (select regexp_split_to_array(btrim(coalesce(p, '')), '\s+') w) x
$$;

create or replace function public.club_mij(p_token text)
 returns jsonb language plpgsql stable security definer set search_path to ''
as $function$
declare
  me  int  := club.sessie(p_token);
  vb  text := nullif(current_setting('club.voorbeeld', true), '');
  echt_beheerder boolean;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  echt_beheerder := exists (select 1 from club.rollen where speler_id = me and rol = 'beheerder');
  return jsonb_build_object(
    'naam', club.voornaam_eerst(club.naam(me)),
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
end $function$;

-- terugdraaien: in club_mij 'naam', club.naam(me) terugzetten; drop function club.voornaam_eerst(text);
