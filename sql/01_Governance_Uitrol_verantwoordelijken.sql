-- 01_Governance – Uitrol clubapp: verantwoordelijke = lid, punten in MyBTC, meldingen
-- Beslissingen CLM 17/12/2026:
--   1. kiezen uit alle leden met een login (zoeken), mensen met een clubrol bovenaan
--   2. de verantwoordelijke mag zijn eigen punt afvinken, ook zonder wijzigrechten
--   3. melding bij toewijzing en de dag vóór de deadline (enkel wie meldingen aanzette)
--   4. één lid per item; de vrije tekst "eigenaar" blijft voor externen
-- Een item krijgt het veld "lid" (speler_id) in club.uitrol.data. Namen worden bij het lezen opgezocht, niet bewaard.

-- Lezen: ook wie een punt toegewezen kreeg, mag de planning bekijken (en enkel zijn eigen punten afvinken).
create or replace function public.club_uitrol(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token); u club.uitrol; mag boolean;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  select * into u from club.uitrol where id;
  if not club.heeft(me, array['commissie','communicatie','beheerder'])
     and not exists (select 1 from jsonb_array_elements(u.data->'items') it where (it->>'lid')::int = me) then
    return jsonb_build_object('fout','geen toegang'); end if;
  mag := club.heeft(me, array['communicatie','beheerder']) and coalesce(current_setting('club.voorbeeld', true), '') = '';
  return jsonb_build_object('data', u.data, 'versie', u.versie, 'bijgewerkt', u.bijgewerkt,
    'door', case when u.door is null then null else club.naam(u.door) end,
    'ik', me, 'mag_wijzigen', mag,
    'namen', coalesce((select jsonb_object_agg(l, club.naam(l)) from (select distinct (it->>'lid')::int l
                         from jsonb_array_elements(u.data->'items') it where it ? 'lid') x where l is not null), '{}'::jsonb),
    'kandidaten', case when mag then coalesce((
        select jsonb_agg(jsonb_build_object('id', r.speler_id, 'naam', club.naam(r.speler_id), 'rollen', r.rollen) order by club.naam(r.speler_id))
        from (select speler_id, array_agg(distinct rol order by rol) rollen from club.rollen
              where rol in ('commissie','communicatie','bestuur','beheerder') group by speler_id) r), '[]'::jsonb) end);
end $$;

-- Opslaan: zoals voorheen, plus een melding aan wie er een nieuw punt bij kreeg (één melding per persoon).
create or replace function public.club_uitrol_zet(p_token text, p_data jsonb, p_versie int)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token); v int; oud jsonb; r record;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if coalesce(current_setting('club.voorbeeld', true), '') <> '' then return jsonb_build_object('fout','opslaan staat uit in de voorbeeldmodus'); end if;
  if not club.heeft(me, array['communicatie','beheerder']) then return jsonb_build_object('fout','geen toegang'); end if;
  if jsonb_typeof(p_data->'groepen') <> 'array' or jsonb_typeof(p_data->'items') <> 'array' then return jsonb_build_object('fout','ongeldige gegevens'); end if;
  if octet_length(p_data::text) > 200000 then return jsonb_build_object('fout','te groot'); end if;
  select data into oud from club.uitrol where id;
  update club.uitrol set data = p_data, versie = versie + 1, bijgewerkt = now(), door = me
   where id and versie = p_versie returning versie into v;
  if v is null then return jsonb_build_object('fout','conflict'); end if;
  insert into club.logboek (door, actie, detail) values (me, 'uitrol gewijzigd', 'versie ' || v);
  for r in
    select (n->>'lid')::int lid, count(*) aantal, min(n->>'naam') eerste
    from jsonb_array_elements(p_data->'items') n
    where n ? 'lid' and not coalesce((n->>'af')::boolean, false) and (n->>'lid')::int <> me
      and not exists (select 1 from jsonb_array_elements(oud->'items') o where o->>'id' = n->>'id' and o->>'lid' = n->>'lid')
    group by 1
  loop
    perform club.meld(r.lid, 'uitrol', 'Uitrol clubapp: nieuw punt voor jou',
      case when r.aantal = 1 then r.eerste else r.eerste || ' en nog ' || (r.aantal - 1) || ' andere' end, 'uitrol/');
  end loop;
  return jsonb_build_object('ok', true, 'versie', v);
end $$;

-- Afvinken van één punt: de verantwoordelijke zelf, of communicatie/beheerder.
create or replace function public.club_uitrol_af(p_token text, p_item text, p_af boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token); u club.uitrol; ix int; it jsonb; v int;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if coalesce(current_setting('club.voorbeeld', true), '') <> '' then return jsonb_build_object('fout','opslaan staat uit in de voorbeeldmodus'); end if;
  select * into u from club.uitrol where id for update;
  select e.i - 1, e.x into ix, it from jsonb_array_elements(u.data->'items') with ordinality e(x, i) where e.x->>'id' = p_item;
  if ix is null then return jsonb_build_object('fout','onbekend punt'); end if;
  if coalesce((it->>'lid')::int, 0) <> me and not club.heeft(me, array['communicatie','beheerder']) then return jsonb_build_object('fout','geen toegang'); end if;
  it := case when p_af then it || '{"af":true}'::jsonb else it - 'af' end;
  update club.uitrol set data = jsonb_set(data, array['items', ix::text], it), versie = versie + 1, bijgewerkt = now(), door = me
   where id returning versie into v;
  insert into club.logboek (door, actie, detail) values (me, case when p_af then 'uitrol afgerond' else 'uitrol heropend' end, it->>'naam');
  return jsonb_build_object('ok', true, 'versie', v);
end $$;

-- Herinnering de dag vóór de deadline. Wordt dagelijks aangeroepen (GitHub Actions); één keer per persoon per dag.
create table if not exists club.uitrol_herinnerd (speler int not null, datum date not null, primary key (speler, datum));
alter table club.uitrol_herinnerd enable row level security;
revoke all on club.uitrol_herinnerd from public, anon, authenticated;

create or replace function public.club_uitrol_herinneren()
returns int language plpgsql security definer set search_path = '' as $$
declare morgen date := (now() at time zone 'Europe/Brussels')::date + 1; r record; n int := 0;
begin
  for r in
    select (it->>'lid')::int lid, count(*) aantal, min(it->>'naam') eerste
    from club.uitrol u, jsonb_array_elements(u.data->'items') it
    where u.id and it ? 'lid' and not coalesce((it->>'af')::boolean, false)
      and coalesce(it->>'eind', it->>'start')::date = morgen
    group by 1
  loop
    insert into club.uitrol_herinnerd (speler, datum) values (r.lid, morgen) on conflict do nothing;
    if found then
      perform club.meld(r.lid, 'uitrol_herinnering', 'Morgen: uitrol clubapp',
        case when r.aantal = 1 then r.eerste else r.eerste || ' en nog ' || (r.aantal - 1) || ' andere' end, 'uitrol/');
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;

revoke all on function public.club_uitrol_af(text,text,boolean), public.club_uitrol_herinneren() from public;
grant execute on function public.club_uitrol(text), public.club_uitrol_zet(text,jsonb,int), public.club_uitrol_af(text,text,boolean),
  public.club_uitrol_herinneren() to anon, authenticated;

-- MyBTC: openstaande uitrolpunten van dit lid (deadline = einde, anders datum); te laat = "Afwerken".
do $do$
declare f text := pg_get_functiondef('public.club_mijn_week(text,integer)'::regprocedure);
        anker text := E'\n  ) q), ''[]''::jsonb));';
        extra text := $x$
    union all
    select jsonb_build_object('soort','uitrol', 'wanneer', coalesce(it->>'eind', it->>'start'),
      'titel', it->>'naam',
      'detail', concat_ws(' · ', 'Uitrol clubapp', case when coalesce(it->>'eind', it->>'start')::date < nu::date then 'te laat' end),
      'actie', case when coalesce(it->>'eind', it->>'start')::date <= nu::date then 'Afwerken' end,
      'url', 'uitrol/') x
    from club.uitrol u, jsonb_array_elements(u.data->'items') it
    where u.id and (it->>'lid')::int = me and not coalesce((it->>'af')::boolean, false)
      and coalesce(it->>'eind', it->>'start')::date < tot::date$x$;
begin
  if position('''uitrol''' in f) > 0 then return; end if;                 -- al toegevoegd
  if (length(f) - length(replace(f, anker, ''))) / length(anker) <> 1 then raise exception 'anker niet gevonden in club_mijn_week'; end if;
  execute replace(f, anker, extra || anker);
end $do$;
