-- =====================================================================
-- Padellessen – drie aanpassingen (beslissingen Chris, 10/12/2026). Migratie club_les_goedkeuring_reeks_aantal.
--
-- 1. Groepslessen: een voorstel van een trainer moet altijd goedgekeurd worden door een hoofdcoach,
--    vóór het terrein gereserveerd wordt. Nieuwe status 'aangevraagd' (wacht op goedkeuring) vóór
--    'voorgesteld' (wacht op terrein). Een hoofdcoach mag ook zijn eigen voorstel goedkeuren.
--    Afkeuren kan enkel met een reden; de trainer ziet die in zijn agenda.
-- 2. 5-wekenregel: enkel de EERSTE les van een reeks moet binnen 5 weken vallen; de volgende lessen
--    mogen later (hoogstens 4 weken na de eerste). Geldt voor groeps- en privélessen.
-- 3. Privéles: het lid kan aangeven hoeveel lessen het wenst (1 tot 10, optioneel).
--
-- Het script past de bestaande functies aan op de plaats zelf (zoek en vervang met controle) en is
-- herhaalbaar: een tweede keer uitvoeren verandert niets. Staat een te vervangen tekst er niet,
-- dan stopt het script zonder iets te wijzigen.
-- Volgorde: eerst dit script, dan pas de pagina (lessen/index.html) publiceren. De oude pagina blijft
-- werken na dit script.
-- =====================================================================
begin;

create or replace function pg_temp.vervang(d text, oud text, nieuw text) returns text language plpgsql as $v$
begin
  if position(nieuw in d) > 0 then return d; end if;
  if position(oud in d) = 0 then raise exception 'migratie: tekst niet gevonden: %', left(oud, 90); end if;
  return replace(d, oud, nieuw);
end $v$;

-- ---------------------------------------------------------------- kolommen en statussen
alter table club.les_aanvragen add column if not exists aantal int;
alter table club.les_aanvragen drop constraint if exists les_aanvragen_aantal_check;
alter table club.les_aanvragen add constraint les_aanvragen_aantal_check check (aantal between 1 and 10);

alter table club.les_momenten add column if not exists beoordeeld_door int;
alter table club.les_momenten add column if not exists beoordeeld_op timestamptz;
alter table club.les_momenten add column if not exists afkeur_reden text;
alter table club.les_momenten drop constraint if exists les_momenten_status_check;
alter table club.les_momenten add constraint les_momenten_status_check
  check (status in ('aangevraagd', 'voorgesteld', 'open', 'bevestigd', 'gesloten'));

-- ---------------------------------------------------------------- 5 weken vanaf de eerste les
do $a$
declare d text;
begin
  if to_regprocedure('club.les_controle(integer,timestamp without time zone,integer,integer,bigint)') is not null then
    d := pg_get_functiondef('club.les_controle(integer,timestamp without time zone,integer,integer,bigint)'::regprocedure);
    d := pg_temp.vervang(d, 'p_negeer bigint DEFAULT NULL::bigint)',
                            'p_negeer bigint DEFAULT NULL::bigint, p_reeks_start timestamp without time zone DEFAULT NULL::timestamp without time zone)');
    d := pg_temp.vervang(d, $o$  if p_start::date > (club.nu())::date + 35 then return 'meer dan 5 weken vooruit'; end if;$o$,
$n$  if coalesce(p_reeks_start, p_start)::date > (club.nu())::date + 35 then
    return case when p_reeks_start is null or p_reeks_start = p_start then 'meer dan 5 weken vooruit'
                else 'de eerste les van de reeks valt meer dan 5 weken vooruit' end;
  end if;
  if p_start::date > coalesce(p_reeks_start, p_start)::date + 28 then return 'meer dan 4 weken na de eerste les van de reeks'; end if;$n$);
    drop function club.les_controle(integer,timestamp without time zone,integer,integer,bigint);
    execute d;
    revoke all on function club.les_controle(integer,timestamp without time zone,integer,integer,bigint,timestamp without time zone) from public, anon, authenticated;
  end if;

  d := pg_get_functiondef('public.club_les_controle(text,jsonb)'::regprocedure);
  d := pg_temp.vervang(d, $o$club.les_controle(me, (x->>'start')::timestamp, (x->>'duur')::int, (x->>'terrein')::int));$o$,
$n$club.les_controle(me, (x->>'start')::timestamp, (x->>'duur')::int, (x->>'terrein')::int, null,
                        (select min((e->>'start')::timestamp) from jsonb_array_elements(p_momenten) e)));$n$);
  execute d;
end $a$;

-- ---------------------------------------------------------------- voorstellen: groepsles wacht op goedkeuring
do $b$
declare d text;
begin
  d := pg_get_functiondef('public.club_les_voorstellen(text,jsonb)'::regprocedure);
  d := pg_temp.vervang(d, $o$else r := club.les_controle(me, st, (x->>'duur')::int, (x->>'terrein')::int); end if;$o$,
$n$else r := club.les_controle(me, st, (x->>'duur')::int, (x->>'terrein')::int, null,
                                (select min((e->>'start')::timestamp) from jsonb_array_elements(p_momenten) e)); end if;$n$);
  d := pg_temp.vervang(d, 'terrein, reeks, thema, voor_speler, aanvraag)', 'terrein, reeks, thema, voor_speler, aanvraag, status)');
  d := pg_temp.vervang(d, $o$(x->>'terrein')::int, rk, th, a.speler, a.id)$o$,
                          $n$(x->>'terrein')::int, rk, th, a.speler, a.id, case when soort = 'groep' then 'aangevraagd' else 'voorgesteld' end)$n$);
  d := pg_temp.vervang(d, $o$  return jsonb_build_object('ok', ok, 'geweigerd', nee, 'bericht', bericht, 'reeks', rk);$o$,
$n$  -- Groepsles: eerst goedkeuring door een hoofdcoach; het bericht voor de terreinreservatie volgt pas daarna.
  if soort = 'groep' then
    bericht := null;
    perform club.meld(hc.speler_id, 'les_goedkeuren', 'Groepsles goed te keuren',
              club.naam(me) || ' stelt ' || case when n > 1 then 'een reeks van ' || n || ' groepslessen' else 'een groepsles' end || ' voor.',
              'lessen/#opvolgen')
       from club.rollen hc where hc.rol = 'hoofdcoach' and hc.speler_id <> me;
  end if;
  return jsonb_build_object('ok', ok, 'geweigerd', nee, 'bericht', bericht, 'reeks', rk, 'goedkeuring', soort = 'groep');$n$);
  execute d;
end $b$;

-- Bericht voor de terreinreservatie (zelfde tekst als bij het voorstellen), nu op te vragen na de goedkeuring.
create or replace function club.les_bericht(p_ids bigint[]) returns text
language sql stable security definer set search_path to '' as $f$
  select 'Te reserveren in Elit – padellessen ' || club.naam(min(m.trainer))
         || case when count(*) > 1 then ' (reeks van ' || count(*) || ' lessen)' else '' end || E'\n' ||
         string_agg((array['ma','di','wo','do','vr','za','zo'])[extract(isodow from m.start)::int] || ' ' ||
                    to_char(m.start, 'DD/MM HH24:MI') || '–' || to_char(m.start + make_interval(mins => m.duur), 'HH24:MI') ||
                    ' · terrein ' || m.terrein || ' · ' ||
                    case when m.soort = 'groep' then 'groepsles ' || case when m.niveau_min = m.niveau_max then 'P' || m.niveau_min
                                                                         else 'P' || m.niveau_min || '–P' || m.niveau_max end
                         else 'privéles' end,
                    E'\n' order by m.start)
    from club.les_momenten m where m.id = any(p_ids)
$f$;
revoke all on function club.les_bericht(bigint[]) from public, anon, authenticated;

-- Hoofdcoach: lijst van voorstellen die op goedkeuring wachten (per reeks).
create or replace function public.club_les_goedkeuringen(p_token text) returns jsonb
language plpgsql stable security definer set search_path to '' as $f$
declare me int := club.sessie(p_token);
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if not club.heeft(me, array['hoofdcoach']) then return jsonb_build_object('fout','enkel voor de hoofdcoach'); end if;
  return jsonb_build_object('reeksen', coalesce((select jsonb_agg(q.r order by q.eerste) from (
    select min(m.start) as eerste,
           jsonb_build_object('moment', min(m.id), 'reeks', m.reeks, 'trainer', club.naam(min(m.trainer)), 'eigen', min(m.trainer) = me,
             'aangemaakt', min(m.aangemaakt), 'lessen', count(*), 'niveau_min', min(m.niveau_min), 'niveau_max', max(m.niveau_max),
             'momenten', jsonb_agg(jsonb_build_object('start', m.start, 'duur', m.duur, 'terrein', m.terrein, 'thema', t.naam) order by m.start)) as r
      from club.les_momenten m left join club.les_themas t on t.code = m.thema
     where m.status = 'aangevraagd' and m.soort = 'groep' and m.start > club.nu()
     group by coalesce(m.reeks, -m.id), m.reeks) q), '[]'));
end $f$;

-- Hoofdcoach: een voorstel (de hele reeks) goedkeuren of afkeuren.
create or replace function public.club_les_goedkeur(p_token text, p_moment bigint, p_actie text, p_reden text default null) returns jsonb
language plpgsql security definer set search_path to '' as $f$
declare me int := club.sessie(p_token); m club.les_momenten; ids bigint[]; n int;
        red text := nullif(left(trim(coalesce(p_reden, '')), 300), '');
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if not club.heeft(me, array['hoofdcoach']) then return jsonb_build_object('fout','enkel de hoofdcoach keurt groepslessen goed'); end if;
  if p_actie is null or p_actie not in ('goedkeuren','afkeuren') then return jsonb_build_object('fout','onbekende actie'); end if;
  select * into m from club.les_momenten where id = p_moment;
  if m.id is null or m.status <> 'aangevraagd' then return jsonb_build_object('fout','dit voorstel wacht niet (meer) op goedkeuring'); end if;
  if p_actie = 'afkeuren' and red is null then return jsonb_build_object('fout','geef een reden voor de trainer'); end if;
  select array_agg(x.id order by x.start) into ids from (
    select lm.id, lm.start from club.les_momenten lm
     where lm.status = 'aangevraagd' and (lm.id = m.id or (m.reeks is not null and lm.reeks = m.reeks)) for update) x;
  n := coalesce(array_length(ids, 1), 0);
  if p_actie = 'goedkeuren' then
    update club.les_momenten set status = 'voorgesteld', beoordeeld_door = me, beoordeeld_op = now() where id = any(ids);
    insert into club.logboek (door, actie, speler_id, detail)
    values (me, 'groepsles goedgekeurd', m.trainer, n::text || case when m.reeks is not null then ' (reeks ' || m.reeks || ')' else '' end);
    if m.trainer <> me then
      perform club.meld(m.trainer, 'les_goedgekeurd', 'Groepsles goedgekeurd',
        'Je voorstel is goedgekeurd. Laat het terrein reserveren en meld dat in je agenda.', 'lessen/#lesgeven-agenda');
    end if;
    return jsonb_build_object('ok', true, 'lessen', n, 'bericht', club.les_bericht(ids));
  end if;
  update club.les_momenten set status = 'gesloten', gesloten_op = now(), beoordeeld_door = me, beoordeeld_op = now(), afkeur_reden = red where id = any(ids);
  insert into club.logboek (door, actie, speler_id, detail)
  values (me, 'groepsles afgekeurd', m.trainer, n::text || case when m.reeks is not null then ' (reeks ' || m.reeks || ')' else '' end || ': ' || red);
  if m.trainer <> me then
    perform club.meld(m.trainer, 'les_afgekeurd', 'Groepsles niet goedgekeurd',
      'Je voorstel voor een groepsles is niet goedgekeurd. De reden staat in je agenda.', 'lessen/#lesgeven-agenda');
  end if;
  return jsonb_build_object('ok', true, 'lessen', n);
end $f$;

-- Trainer van de les (of hoofdcoach): het bericht voor de terreinreservatie opnieuw opvragen.
create or replace function public.club_les_bericht(p_token text, p_moment bigint) returns jsonb
language plpgsql stable security definer set search_path to '' as $f$
declare me int := club.sessie(p_token); m club.les_momenten;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  select * into m from club.les_momenten where id = p_moment;
  if m.id is null or (m.trainer <> me and not club.heeft(me, array['hoofdcoach'])) then
    return jsonb_build_object('fout','enkel de trainer van deze les of de hoofdcoach');
  end if;
  if m.status <> 'voorgesteld' then return jsonb_build_object('fout','dit moment wacht niet op een terrein'); end if;
  return jsonb_build_object('bericht', club.les_bericht(array(
    select lm.id from club.les_momenten lm
     where lm.status = 'voorgesteld' and (lm.id = m.id or (m.reeks is not null and lm.reeks = m.reeks)))));
end $f$;

revoke all on function public.club_les_goedkeuringen(text) from public;
revoke all on function public.club_les_goedkeur(text, bigint, text, text) from public;
revoke all on function public.club_les_bericht(text, bigint) from public;
grant execute on function public.club_les_goedkeuringen(text) to anon, authenticated;
grant execute on function public.club_les_goedkeur(text, bigint, text, text) to anon, authenticated;
grant execute on function public.club_les_bericht(text, bigint) to anon, authenticated;

-- ---------------------------------------------------------------- privéles: gewenst aantal lessen
do $c$
declare d text;
begin
  if to_regprocedure('public.club_les_aanvraag(text,integer,text[],text,boolean,jsonb)') is not null then
    d := pg_get_functiondef('public.club_les_aanvraag(text,integer,text[],text,boolean,jsonb)'::regprocedure);
    d := pg_temp.vervang(d, $o$p_voorstellen jsonb DEFAULT '[]'::jsonb)$o$, $n$p_voorstellen jsonb DEFAULT '[]'::jsonb, p_aantal integer DEFAULT NULL::integer)$n$);
    d := pg_temp.vervang(d, $o$  if array_length(p_themas,1) > 3 then return jsonb_build_object('fout','kies hoogstens 3 domeinen'); end if;$o$,
$n$  if array_length(p_themas,1) > 3 then return jsonb_build_object('fout','kies hoogstens 3 domeinen'); end if;
  if p_aantal is not null and p_aantal not between 1 and 10 then return jsonb_build_object('fout','kies 1 tot 10 lessen'); end if;$n$);
    d := pg_temp.vervang(d, '(speler, trainer, themas, bericht, akkoord_op, voorstellen)', '(speler, trainer, themas, bericht, akkoord_op, voorstellen, aantal)');
    d := pg_temp.vervang(d, 'now(), vs)', 'now(), vs, p_aantal)');
    drop function public.club_les_aanvraag(text,integer,text[],text,boolean,jsonb);
    execute d;
    revoke all on function public.club_les_aanvraag(text,integer,text[],text,boolean,jsonb,integer) from public;
    grant execute on function public.club_les_aanvraag(text,integer,text[],text,boolean,jsonb,integer) to anon, authenticated;
  end if;

  d := pg_get_functiondef('public.club_les_trainer(text)'::regprocedure);
  d := pg_temp.vervang(d, $o$'aangemaakt', a.aangemaakt, 'bericht', a.bericht,$o$, $n$'aangemaakt', a.aangemaakt, 'bericht', a.bericht, 'aantal', a.aantal,$n$);
  d := pg_temp.vervang(d, $o$'aanvraag', m.aanvraag,$o$, $n$'aanvraag', m.aanvraag, 'afkeur_reden', m.afkeur_reden,$n$);
  execute d;

  d := pg_get_functiondef('public.club_les_data(text)'::regprocedure);
  d := pg_temp.vervang(d, $o$'bericht', a.bericht, 'reden', a.reden,$o$, $n$'bericht', a.bericht, 'aantal', a.aantal, 'reden', a.reden,$n$);
  -- Leden zien de volledige reeks: de eerste les valt binnen 5 weken, de laatste hoogstens 4 weken later.
  d := pg_temp.vervang(d, $o$m.start < club.nu() + interval '36 days'$o$, $n$m.start < club.nu() + interval '64 days'$n$);
  execute d;
end $c$;

-- ---------------------------------------------------------------- MyBTC: taak voor de hoofdcoach, status voor de trainer
do $e$
declare d text;
begin
  d := pg_get_functiondef('public.club_mijn_week(text,integer)'::regprocedure);
  d := pg_temp.vervang(d, $o$when 'voorgesteld' then 'wacht op terrein' else 'open' end),$o$,
                          $n$when 'voorgesteld' then 'wacht op terrein' when 'aangevraagd' then 'wacht op goedkeuring' else 'open' end),$n$);
  d := pg_temp.vervang(d,
$o$    from club.les_aanvragen a where a.trainer = me and club.heeft(me, array['trainer']) and a.status = 'open'
    having count(*) > 0
    union all$o$,
$n$    from club.les_aanvragen a where a.trainer = me and club.heeft(me, array['trainer']) and a.status = 'open'
    having count(*) > 0
    union all
    select jsonb_build_object('soort','les', 'wanneer', null,
      'titel', count(distinct coalesce(gm.reeks, -gm.id)) || case when count(distinct coalesce(gm.reeks, -gm.id)) = 1 then ' voorstel' else ' voorstellen' end || ' voor een groepsles',
      'detail', 'Wacht op goedkeuring door de hoofdcoach', 'actie', 'Voorstellen beoordelen', 'url', 'lessen/#opvolgen') x
    from club.les_momenten gm where club.heeft(me, array['hoofdcoach']) and gm.status = 'aangevraagd' and gm.soort = 'groep' and gm.start > nu
    having count(*) > 0
    union all$n$);
  execute d;
end $e$;

insert into club.logboek (door, actie, detail)
values (1330742, 'migratie', 'lessen: goedkeuring groepslessen door hoofdcoach, 5 weken vanaf de eerste les, gewenst aantal privélessen');

notify pgrst, 'reload schema';

commit;
