-- =====================================================================
-- Clublogin – Gebruik: filter op rol (19/12/2026, akkoord CLM)
-- 1. Nieuwe parameter p_filter: 'zonder_beheerders' (leden met de rol beheerder tellen niet mee) of
--    'zonder_rollen' (niemand met een toegekende rol telt mee; kapiteins blijven wel meetellen, dat is
--    geen toegekende rol). Leeg of iets anders = iedereen. Geldt voor alle cijfers, ook de vorige periode.
--    Het rapport per lid (p_speler) negeert de filter.
-- 2. Rechtzetting: "leden met code" telde enkel de oude codes (club.toegang). Sinds de registratie met
--    e-mail en wachtwoord tellen nu accounts én codes.
-- Enkel lezen. De oude functie met 4 parameters wordt vervangen (anders is de oproep dubbelzinnig).
-- =====================================================================

drop function if exists public.club_beheer_gebruik(text, date, date, integer);

CREATE OR REPLACE FUNCTION public.club_beheer_gebruik(p_token text, p_van date DEFAULT NULL::date, p_tot date DEFAULT NULL::date, p_speler integer DEFAULT NULL::integer, p_filter text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  me int := club.sessie(p_token);
  vandaag date := (now() at time zone 'Europe/Brussels')::date;
  v_tot date := least(coalesce(p_tot, vandaag), vandaag);
  v_van date := coalesce(p_van, v_tot - 29);
  v_dagen int; v_vvan date; v_vtot date;
  -- filter (19/12/2026): 'zonder_beheerders' of 'zonder_rollen' laat die leden uit alle cijfers; niet in het rapport per lid
  v_filter text := case when p_speler is null and p_filter in ('zonder_beheerders', 'zonder_rollen') then p_filter else 'alle' end;
  r jsonb;
begin
  if me is null or not club.heeft(me, array['beheerder']) then return jsonb_build_object('fout', 'enkel voor beheerders'); end if;
  if v_van > v_tot then v_van := v_tot; end if;
  v_dagen := v_tot - v_van + 1; v_vtot := v_van - 1; v_vvan := v_van - v_dagen;

  with
  uit as (select distinct speler_id from club.rollen
           where (v_filter = 'zonder_beheerders' and rol = 'beheerder') or v_filter = 'zonder_rollen'),
  gb as (select * from club.gebruik u where not exists (select 1 from uit where uit.speler_id = u.speler_id)),
  g as (select * from gb where dag between v_van and v_tot and (p_speler is null or speler_id = p_speler)),
  b as (select * from g where pagina <> 'aanmelding'),
  vb as (select * from gb where dag between v_vvan and v_vtot and pagina <> 'aanmelding' and (p_speler is null or speler_id = p_speler)),
  -- leden die kunnen aanmelden: een account (e-mail en wachtwoord) of nog een oude code
  codes as (select l.speler_id from club.v_lid l
             where (exists (select 1 from club.accounts a where a.speler_id = l.speler_id)
                    or exists (select 1 from club.toegang t where t.speler_id = l.speler_id))
               and not exists (select 1 from uit where uit.speler_id = l.speler_id)),
  rolset as (
    select speler_id, rol from club.rollen where speler_id in (select speler_id from codes)
    union select distinct speler_id, 'kapitein' from club.v_kapiteins where speler_id in (select speler_id from codes)
  )
  select jsonb_build_object(
    'van', v_van, 'tot', v_tot, 'dagen', v_dagen, 'vorige_van', v_vvan, 'vorige_tot', v_vtot, 'filter', v_filter,
    'eerste_meting', (select min(dag) from club.gebruik),
    'lid', case when p_speler is null then null else jsonb_build_object(
      'speler_id', p_speler, 'naam', club.naam(p_speler),
      'rollen', coalesce((select jsonb_agg(rol order by rol) from rolset where speler_id = p_speler), '[]'),
      'heeft_code', exists (select 1 from codes where speler_id = p_speler),
      'eerst_actief', (select min(eerste) from club.gebruik where speler_id = p_speler and pagina <> 'aanmelding'),
      'laatst_actief', (select max(laatste) from club.gebruik where speler_id = p_speler and pagina <> 'aanmelding'),
      'actieve_dagen', (select count(distinct dag) from b),
      'aanmeldingen_totaal', (select coalesce(sum(aantal), 0) from club.gebruik where speler_id = p_speler and pagina = 'aanmelding')) end,
    'kpi', jsonb_build_object(
      'actief', (select count(distinct speler_id) from b),
      'actief_vorig', (select count(distinct speler_id) from vb),
      'bezoeken', (select coalesce(sum(aantal), 0) from b),
      'bezoeken_vorig', (select coalesce(sum(aantal), 0) from vb),
      'aanmeldingen', (select coalesce(sum(aantal), 0) from g where pagina = 'aanmelding'),
      'met_code', (select count(*) from codes),
      'actief_7', (select count(distinct speler_id) from gb where dag > vandaag - 7 and pagina <> 'aanmelding'),
      'actief_30', (select count(distinct speler_id) from gb where dag > vandaag - 30 and pagina <> 'aanmelding'),
      'nooit', (select count(*) from codes c where not exists (select 1 from club.gebruik u where u.speler_id = c.speler_id)),
      'actieve_dagen_gem', (select round(avg(n), 1) from (select count(distinct dag) n from b group by speler_id) x)),
    'per_dag', (select coalesce(jsonb_agg(jsonb_build_object('dag', d::date, 'leden', coalesce(x.leden, 0), 'bezoeken', coalesce(x.bezoeken, 0)) order by d), '[]')
                  from generate_series(v_van, v_tot, interval '1 day') d
                  left join (select dag, count(distinct speler_id) leden, sum(aantal) bezoeken from b group by dag) x on x.dag = d::date),
    'paginas', (select coalesce(jsonb_agg(p order by (p->>'bezoeken')::int desc), '[]') from (
                  select jsonb_build_object('pagina', pagina, 'bezoeken', sum(aantal), 'leden', count(distinct speler_id),
                    'vorig', (select coalesce(sum(aantal), 0) from vb where vb.pagina = b.pagina),
                    'onderdelen', (select coalesce(jsonb_agg(jsonb_build_object('onderdeel', onderdeel, 'bezoeken', n, 'leden', l) order by n desc), '[]')
                                     from (select onderdeel, sum(aantal) n, count(distinct speler_id) l from b b2
                                            where b2.pagina = b.pagina and b2.onderdeel <> '' group by onderdeel) o)) p
                  from b group by pagina) q),
    'weekdag', (select coalesce(jsonb_agg(jsonb_build_object('dag', w, 'bezoeken', coalesce(x.n, 0), 'leden', coalesce(x.l, 0)) order by w), '[]')
                  from generate_series(1, 7) w
                  left join (select extract(isodow from dag)::int wd, sum(aantal) n, count(distinct speler_id) l from b group by 1) x on x.wd = w),
    'apparaat', (select coalesce(jsonb_agg(jsonb_build_object('apparaat', coalesce(nullif(apparaat, ''), 'onbekend'), 'bezoeken', n, 'leden', l) order by n desc), '[]')
                   from (select apparaat, sum(aantal) n, count(distinct speler_id) l from b group by apparaat) x),
    'rollen', (select coalesce(jsonb_agg(jsonb_build_object('rol', rol, 'met_code', n, 'actief', a) order by volg), '[]') from (
                 select 'lid' rol, 0 volg, (select count(*) from codes) n, (select count(distinct speler_id) from b) a
                 union all
                 select rs.rol, case rs.rol when 'kapitein' then 1 when 'trainer' then 2 when 'hoofdcoach' then 3 when 'commissie' then 4
                                            when 'bestuur' then 5 when 'wedstrijdleider' then 6 else 7 end,
                        count(*), count(*) filter (where exists (select 1 from b where b.speler_id = rs.speler_id))
                   from rolset rs group by rs.rol) x),
    'leden', (select coalesce(jsonb_agg(jsonb_build_object('speler_id', speler_id, 'naam', club.naam(speler_id), 'laatst', laatst, 'dagen', dagen, 'bezoeken', bezoeken,
                 'pagina', (select pagina from b b3 where b3.speler_id = x.speler_id group by pagina order by sum(aantal) desc, pagina limit 1))
                 order by laatst desc), '[]')
               from (select speler_id, max(laatste) laatst, count(distinct dag) dagen, sum(aantal) bezoeken from b group by speler_id) x),
    'niet_actief', (select coalesce(jsonb_agg(jsonb_build_object('speler_id', c.speler_id, 'naam', club.naam(c.speler_id),
                       'laatst', (select max(laatste) from club.gebruik u where u.speler_id = c.speler_id and u.pagina <> 'aanmelding'))
                       order by club.naam(c.speler_id)), '[]')
                     from codes c where p_speler is null and not exists (select 1 from b where b.speler_id = c.speler_id))
  ) into r;
  return r;
end $function$;

revoke all on function public.club_beheer_gebruik(text, date, date, integer, text) from public;
grant execute on function public.club_beheer_gebruik(text, date, date, integer, text) to anon, authenticated;
