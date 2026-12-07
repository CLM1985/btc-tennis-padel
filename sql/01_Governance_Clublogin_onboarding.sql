-- 01_Governance – Clublogin: rondleiding (onboarding) bij de eerste aanmelding
-- Beslissingen CLM 7/12/2026:
--   volgorde App → Meldingen → Agenda → MyBTC; automatisch bij de eerste aanmelding, elke stap met "Later";
--   voortgang per lid opslaan (KPI); leden die de app al gebruikten krijgen de rondleiding niet.
-- Schrijft enkel in schema club, via de functies hieronder. Niet in de voorbeeldmodus.

create table if not exists club.onboarding (
  speler_id  int primary key,
  status     text not null default 'bezig' check (status in ('bestaand','bezig','afgerond','gestopt')),
  stappen    jsonb not null default '{}'::jsonb,   -- {"app":"gedaan","meldingen":"later",...}
  gestart    timestamptz not null default now(),
  bijgewerkt timestamptz not null default now()
);
alter table club.onboarding enable row level security;
revoke all on club.onboarding from public, anon, authenticated;

-- Wie de clublogin al gebruikte vóór de rondleiding bestond, krijgt ze niet (beslissing 4).
insert into club.onboarding (speler_id, status)
select speler_id, 'bestaand' from (select speler_id from club.gebruik union select speler_id from club.sessies) b
where speler_id is not null
on conflict (speler_id) do nothing;

-- Moet de rondleiding getoond worden? Enkel wie nog geen rij heeft, en nooit in de voorbeeldmodus.
create or replace function public.club_onboarding(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token); r club.onboarding;
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  select * into r from club.onboarding where speler_id = me;
  return jsonb_build_object(
    'toon', r.speler_id is null and coalesce(current_setting('club.voorbeeld', true), '') = '',
    'status', r.status, 'stappen', coalesce(r.stappen, '{}'::jsonb));
end $$;

-- Een stap bewaren. p_stap: start | app | meldingen | agenda | mybtc | einde | stop
-- p_status (per stap): gedaan | later | nvt
create or replace function public.club_onboarding_zet(p_token text, p_stap text, p_status text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token);
begin
  if me is null then return jsonb_build_object('fout','niet aangemeld'); end if;
  if coalesce(current_setting('club.voorbeeld', true), '') <> '' then return jsonb_build_object('ok', false, 'voorbeeld', true); end if;
  if p_stap not in ('start','app','meldingen','agenda','mybtc','einde','stop') then return jsonb_build_object('fout','onbekende stap'); end if;
  if p_stap in ('app','meldingen','agenda','mybtc') and coalesce(p_status,'') not in ('gedaan','later','nvt') then
    return jsonb_build_object('fout','onbekende status'); end if;
  insert into club.onboarding (speler_id) values (me) on conflict (speler_id) do nothing;
  update club.onboarding set
    stappen = case when p_stap in ('app','meldingen','agenda','mybtc') then stappen || jsonb_build_object(p_stap, p_status) else stappen end,
    status  = case p_stap when 'einde' then 'afgerond' when 'stop' then 'gestopt'
                          when 'start' then case when status = 'bestaand' then 'bezig' else status end else status end,
    bijgewerkt = now()
  where speler_id = me;
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public.club_onboarding(text), public.club_onboarding_zet(text,text,text) from public;
grant execute on function public.club_onboarding(text), public.club_onboarding_zet(text,text,text) to anon, authenticated;

-- KPI: per stap hoeveel leden "gedaan", "later" of "nvt" kozen (enkel wie de rondleiding kreeg).
create or replace view club.v_onboarding as
select s.stap,
       count(*) filter (where o.stappen->>s.stap = 'gedaan') as gedaan,
       count(*) filter (where o.stappen->>s.stap = 'later')  as later,
       count(*) filter (where o.stappen->>s.stap = 'nvt')    as nvt,
       count(*) filter (where o.status <> 'bestaand')        as rondleidingen
from club.onboarding o cross join (values ('app',1),('meldingen',2),('agenda',3),('mybtc',4)) s(stap, nr)
group by s.stap, s.nr order by s.nr;
revoke all on club.v_onboarding from public, anon, authenticated;
