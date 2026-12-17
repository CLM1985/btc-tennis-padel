-- 01_Governance – Clublogin: profielfoto
-- Beslissingen CLM 17/12/2026:
--   1. altijd vrijwillig (zonder foto: initialen)
--   2. enkel zichtbaar voor aangemelde leden (nooit op publieke pagina's of in Canva-posts)
--   3. geen leeftijdsgrens: wie van de ouders de app mag gebruiken, mag ook een foto opladen
--   4. zin in de privacyverklaring (RvB)
-- Opslag: twee kleine webp/jpeg-versies (128 px voor lijsten, 384 px voor Profiel) als data-URL in club.fotos.
-- Schrijft enkel in schema club. Mag meermaals uitgevoerd worden.

create table if not exists club.fotos (
  speler_id  int primary key,
  klein      text not null,
  groot      text not null,
  versie     int not null default 1,
  bijgewerkt timestamptz not null default now()
);
alter table club.fotos enable row level security;
revoke all on club.fotos from public, anon, authenticated;

create or replace function club.foto_geldig(p text, p_max int) returns boolean language sql immutable as $$
  select p is not null and length(p) <= p_max and p ~ '^data:image/(webp|jpeg);base64,[A-Za-z0-9+/]+=*$'
$$;

-- Eigen foto (kopband en Profiel)
create or replace function public.club_foto_mijn(p_token text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare me int := club.sessie(p_token); f club.fotos;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  select * into f from club.fotos where speler_id = me;
  return jsonb_build_object('id', me, 'naam', club.naam(me), 'klein', f.klein, 'groot', f.groot, 'versie', f.versie);
end $$;

-- Foto's van andere leden (kleine versie), enkel voor aangemelde leden; max. 200 per oproep
create or replace function public.club_fotos(p_token text, p_ids int[])
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare me int := club.sessie(p_token);
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  return coalesce((select jsonb_object_agg(f.speler_id, f.klein) from club.fotos f
                    where f.speler_id = any(p_ids[1:200])), '{}'::jsonb);
end $$;

-- Opladen of vervangen (enkel je eigen foto; niet in de voorbeeldmodus)
create or replace function public.club_foto_zet(p_token text, p_klein text, p_groot text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token); v int;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if coalesce(current_setting('club.voorbeeld', true), '') <> '' then return jsonb_build_object('fout','opslaan staat uit in de voorbeeldmodus'); end if;
  if not club.foto_geldig(p_klein, 40000) or not club.foto_geldig(p_groot, 200000) then return jsonb_build_object('fout','ongeldige afbeelding'); end if;
  insert into club.fotos (speler_id, klein, groot) values (me, p_klein, p_groot)
  on conflict (speler_id) do update set klein = excluded.klein, groot = excluded.groot, versie = club.fotos.versie + 1, bijgewerkt = now()
  returning versie into v;
  insert into club.logboek (door, actie, speler_id, detail) values (me, 'profielfoto gewijzigd', me, null);
  return jsonb_build_object('ok', true, 'versie', v);
end $$;

-- Verwijderen: je eigen foto, of (beheerder) die van een ander lid
create or replace function public.club_foto_wis(p_token text, p_speler int default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token); wie int := coalesce(p_speler, me);
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if coalesce(current_setting('club.voorbeeld', true), '') <> '' then return jsonb_build_object('fout','opslaan staat uit in de voorbeeldmodus'); end if;
  if wie <> me and not club.heeft(me, array['beheerder']) then return jsonb_build_object('fout','geen toegang'); end if;
  delete from club.fotos where speler_id = wie;
  insert into club.logboek (door, actie, speler_id, detail) values (me, 'profielfoto verwijderd', wie, case when wie <> me then 'door beheerder' end);
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public.club_foto_mijn(text), public.club_fotos(text,int[]), public.club_foto_zet(text,text,text), public.club_foto_wis(text,int) from public;
grant execute on function public.club_foto_mijn(text), public.club_fotos(text,int[]), public.club_foto_zet(text,text,text), public.club_foto_wis(text,int) to anon, authenticated;
revoke all on function club.foto_geldig(text,int) from public, anon, authenticated;

-- Ladder: speler-id's meegeven, zodat de pagina de foto's kan opvragen (enkel extra velden; de rest blijft gelijk)
do $do$
declare f text;
begin
  f := pg_get_functiondef('public.ladder_stand(text,text)'::regprocedure);
  if position('''spelers''' in f) = 0 then
    if (length(f) - length(replace(f, $a$'status', s.status,$a$, ''))) / length($a$'status', s.status,$a$) <> 1 then raise exception 'anker ladder_stand'; end if;
    execute replace(f, $a$'status', s.status,$a$,
      $a$'status', s.status, 'spelers', (select jsonb_build_array(p.speler1_id, p.speler2_id) from ladder.ploegen p where p.id = s.ploeg_id),$a$);
  end if;

  f := pg_get_functiondef('public.ladder_mijn(text)'::regprocedure);
  if position('''partner_id''' in f) = 0 then
    if position($a$'partner', ladder.naam(case when p.speler1_id = v_sp then p.speler2_id else p.speler1_id end),$a$ in f) = 0
       or position($a$'tegenstander', ladder.naam(tp.speler1_id) || ' / ' || ladder.naam(tp.speler2_id),$a$ in f) = 0 then raise exception 'anker ladder_mijn'; end if;
    f := replace(f, $a$'partner', ladder.naam(case when p.speler1_id = v_sp then p.speler2_id else p.speler1_id end),$a$,
      $a$'partner', ladder.naam(case when p.speler1_id = v_sp then p.speler2_id else p.speler1_id end),
        'partner_id', case when p.speler1_id = v_sp then p.speler2_id else p.speler1_id end, 'ik_id', v_sp,$a$);
    f := replace(f, $a$'tegenstander', ladder.naam(tp.speler1_id) || ' / ' || ladder.naam(tp.speler2_id),$a$,
      $a$'tegenstander', ladder.naam(tp.speler1_id) || ' / ' || ladder.naam(tp.speler2_id), 'tegen_ids', jsonb_build_array(tp.speler1_id, tp.speler2_id),$a$);
    execute f;
  end if;
end $do$;
