-- =====================================================================
-- TEST voor 01_Governance_Clublogin_lessen_goedkeuring.sql. Verandert niets: het blok voert de migratie en de
-- testen uit en eindigt bewust met een fout ("TESTRESULTAAT ..."), waardoor alles teruggedraaid wordt.
-- De migratie hieronder is een kopie van het migratiescript (zonder begin/commit). Lees het resultaat in de foutmelding.
-- Verwacht: zie de tabel in de pull request.
-- =====================================================================
do $test$
declare res jsonb := '{}'; j jsonb; mom jsonb; mom2 jsonb; mid bigint; mid2 bigint; aid bigint; rk bigint; d0 date := (club.nu())::date; x record; th text;
begin
execute $mig$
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

$mig$;

  -- Tijdelijke sessies (worden mee teruggedraaid): T = trainer, H = hoofdcoach, L = lid
  insert into club.sessies (token_hash, speler_id, verloopt) values
    (encode(extensions.digest('T-test','sha256'),'hex'), 129219, now() + interval '1 hour'),
    (encode(extensions.digest('H-test','sha256'),'hex'), 1633466, now() + interval '1 hour'),
    (encode(extensions.digest('L-test','sha256'),'hex'), 1330742, now() + interval '1 hour');

  -- 01-02: 5 weken vanaf de eerste les
  select jsonb_agg(jsonb_build_object('start', to_char((d0 + 34 + 7*g)::timestamp + time '14:00', 'YYYY-MM-DD"T"HH24:MI'), 'duur', 60, 'terrein', 1, 'soort', 'groep', 'niveau_min', 50, 'niveau_max', 1000, 'thema', '', 'patroon', '', 'aanvraag', null) order by g) into mom from generate_series(0,4) g;
  j := public.club_les_controle('T-test', mom);
  res := res || jsonb_build_object('01_controle_reeks_eerste_dag34', coalesce(j->'fout', (select jsonb_agg(e->'reden') from jsonb_array_elements(j->'momenten') e)));
  select jsonb_agg(jsonb_build_object('start', to_char((d0 + 41 + 7*g)::timestamp + time '14:00', 'YYYY-MM-DD"T"HH24:MI'), 'duur', 60, 'terrein', 1, 'soort', 'groep', 'niveau_min', 50, 'niveau_max', 1000) order by g) into mom2 from generate_series(0,1) g;
  j := public.club_les_controle('T-test', mom2);
  res := res || jsonb_build_object('02_controle_eerste_dag41', (select jsonb_agg(e->'reden') from jsonb_array_elements(j->'momenten') e));

  -- 03-10: groepsles voorstellen, goedkeuren, terrein, zichtbaar voor leden
  j := public.club_les_voorstellen('T-test', mom);
  rk := (j->>'reeks')::bigint; mid := (j->'ok'->0->>'id')::bigint;
  res := res || jsonb_build_object('03_voorstel_groep', jsonb_build_object('fout', j->'fout', 'aantal_ok', jsonb_array_length(j->'ok'), 'bericht', j->'bericht', 'goedkeuring', j->'goedkeuring',
           'statussen', (select string_agg(distinct status, ',') from club.les_momenten where reeks = rk)));
  res := res || jsonb_build_object('04_terrein_voor_goedkeuring', public.club_les_terrein('T-test', mid));
  res := res || jsonb_build_object('05_lid_ziet_voor_goedkeuring', jsonb_array_length(public.club_les_data('L-test')->'momenten'));
  j := public.club_les_goedkeuringen('H-test');
  res := res || jsonb_build_object('06_goedkeuringen_hoofdcoach', jsonb_build_object('reeksen', jsonb_array_length(j->'reeksen'), 'lessen', j->'reeksen'->0->'lessen', 'eigen', j->'reeksen'->0->'eigen'),
                                   '06b_goedkeuringen_trainer', public.club_les_goedkeuringen('T-test'),
                                   '07_mybtc_hoofdcoach', position('voorstel voor een groepsles' in public.club_mijn_week('H-test', 7)::text) > 0,
                                   '07b_mybtc_trainer_geen_taak', position('voor een groepsles' in public.club_mijn_week('T-test', 7)::text) = 0);
  res := res || jsonb_build_object('08_goedkeur_door_trainer', public.club_les_goedkeur('T-test', mid, 'goedkeuren'),
                                   '08b_afkeuren_zonder_reden', public.club_les_goedkeur('H-test', mid, 'afkeuren', '  '));
  j := public.club_les_goedkeur('H-test', mid, 'goedkeuren');
  res := res || jsonb_build_object('09_goedgekeurd', j, '09b_statussen', (select string_agg(distinct status, ',') from club.les_momenten where reeks = rk),
                                   '09c_bericht_trainer_gelijk', (public.club_les_bericht('T-test', mid)->>'bericht') = (j->>'bericht'),
                                   '09d_bericht_lid', public.club_les_bericht('L-test', mid),
                                   '09e_tweede_keer', public.club_les_goedkeur('H-test', mid, 'goedkeuren'));
  for x in select id from club.les_momenten where reeks = rk loop perform public.club_les_terrein('T-test', x.id); end loop;
  j := public.club_les_data('L-test');
  res := res || jsonb_build_object('10_lid_ziet_na_terrein', jsonb_build_object('aantal', jsonb_array_length(j->'momenten'), 'laatste', (select max(e->>'start') from jsonb_array_elements(j->'momenten') e)));

  -- 11: afkeuren met reden
  select jsonb_agg(jsonb_build_object('start', to_char((d0 + 34 + 7*g)::timestamp + time '16:00', 'YYYY-MM-DD"T"HH24:MI'), 'duur', 60, 'terrein', 2, 'soort', 'groep', 'niveau_min', 200, 'niveau_max', 300) order by g) into mom2 from generate_series(0,1) g;
  j := public.club_les_voorstellen('T-test', mom2); mid2 := (j->'ok'->0->>'id')::bigint;
  res := res || jsonb_build_object('11_afkeuren', public.club_les_goedkeur('H-test', mid2, 'afkeuren', 'Te veel lessen op woensdag'),
                                   '11b_trainer_ziet', (select jsonb_agg(jsonb_build_object('status', e->'status', 'reden', e->'afkeur_reden')) from jsonb_array_elements(public.club_les_trainer('T-test')->'momenten') e where (e->>'id')::bigint = mid2),
                                   '11c_wachtrij_leeg', jsonb_array_length(public.club_les_goedkeuringen('H-test')->'reeksen'));

  -- 12-13: privéles met gewenst aantal; privéreeks van 5 weken zonder goedkeuring
  select code into th from club.les_themas order by volgorde limit 1;
  j := public.club_les_aanvraag('L-test', 129219, array[th], 'test', true, '[]'::jsonb, 4); aid := (j->>'id')::bigint;
  res := res || jsonb_build_object('12_aanvraag_4_lessen', j - 'id',
                                   '12b_aanvraag_11_lessen', public.club_les_aanvraag('L-test', 1033451, array[th], 'test', true, '[]'::jsonb, 11),
                                   '12c_aanvraag_oude_oproep', public.club_les_aanvraag('L-test', 1033451, array[th], 'test', true, '[]'::jsonb) - 'id',
                                   '12d_trainer_ziet_aantal', (select jsonb_agg(e->'aantal') from jsonb_array_elements(public.club_les_trainer('T-test')->'aanvragen') e),
                                   '12e_lid_ziet_aantal', (select jsonb_agg(e->'aantal') from jsonb_array_elements(public.club_les_data('L-test')->'aanvragen') e));
  select jsonb_agg(jsonb_build_object('start', to_char((d0 + 34 + 7*g)::timestamp + time '10:00', 'YYYY-MM-DD"T"HH24:MI'), 'duur', 60, 'terrein', 3, 'soort', 'individueel', 'aanvraag', aid) order by g) into mom2 from generate_series(0,4) g;
  j := public.club_les_voorstellen('T-test', mom2);
  res := res || jsonb_build_object('13_prive_reeks_5_weken', jsonb_build_object('fout', j->'fout', 'aantal_ok', jsonb_array_length(j->'ok'), 'geweigerd', j->'geweigerd', 'heeft_bericht', (j->>'bericht') is not null, 'goedkeuring', j->'goedkeuring',
           'statussen', (select string_agg(distinct status, ',') from club.les_momenten where aanvraag = aid)));

  -- 14: wie mag de functies oproepen
  res := res || jsonb_build_object('14_rechten', (select jsonb_object_agg(p.proname, (select string_agg(a.rolname, ',' order by a.rolname) from pg_roles a where has_function_privilege(a.oid, p.oid, 'execute') and a.rolname in ('anon','authenticated')))
           from pg_proc p join pg_namespace n on n.oid = p.pronamespace where (n.nspname = 'public' and p.proname in ('club_les_goedkeuringen','club_les_goedkeur','club_les_bericht','club_les_aanvraag')) or (n.nspname = 'club' and p.proname in ('les_controle','les_bericht'))));
  raise exception 'TESTRESULTAAT %', res::text;
end $test$;
