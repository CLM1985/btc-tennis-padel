-- =====================================================================================================
-- 01_Governance_Clublogin_dagsamenvatting.sql                                BTC Wemmel padelcommissie
-- (CLM, 17/12/2026) Elke avond één gsm-melding naar de beheerders met de stand van de registraties.
-- Vervangt het voorstel "melding per nieuw account" (beslissing: dagelijkse samenvatting).
-- Geen impact op leden: raakt de registratie, het aanmelden en de pagina's niet. Enkel een geplande taak
-- (pg_cron) die om 20:00 (winteruur; 21:00 in de zomer) club.meld() oproept voor elke beheerder.
-- Tekst zonder namen (vergrendelscherm). Niets nieuw en niets open? Dan geen melding.
-- Mag meermaals uitgevoerd worden.
-- =====================================================================================================
create extension if not exists pg_cron;

create or replace function club.dagsamenvatting() returns void
language plpgsql security definer set search_path = '' as $$
declare b int; nieuw int; totaal int; leden int; open_m int; tekst text;
  vandaag timestamptz := date_trunc('day', now() at time zone 'Europe/Brussels') at time zone 'Europe/Brussels';
begin
  nieuw  := (select count(*) from club.accounts where aangemaakt >= vandaag);
  totaal := (select count(*) from club.accounts);
  leden  := (select count(*) from club.v_lid);
  open_m := (select count(*) from club.registratie_meldingen where afgehandeld_op is null);
  if nieuw = 0 and open_m = 0 then return; end if;
  tekst := 'Vandaag ' || nieuw || case when nieuw = 1 then ' nieuw account' else ' nieuwe accounts' end
        || '. Nu ' || totaal || ' accounts op ' || leden || ' leden.'
        || case when open_m > 0 then ' ' || open_m || case when open_m = 1 then ' melding wacht' else ' meldingen wachten' end || ' op jou.' else '' end;
  for b in select speler_id from club.rollen where rol = 'beheerder' loop
    perform club.meld(b, 'dagsamenvatting', 'MyBTC vandaag', tekst, 'beheer/#registraties');
  end loop;
exception when others then
  raise warning 'dagsamenvatting niet verstuurd: %', sqlerrm;
end $$;
revoke all on function club.dagsamenvatting() from public, anon, authenticated;

-- elke dag om 19:00 UTC = 20:00 in België (winteruur)
select cron.schedule('mybtc-dagsamenvatting', '0 19 * * *', $$select club.dagsamenvatting()$$);

-- controle:   select * from cron.job where jobname = 'mybtc-dagsamenvatting';
--             select * from cron.job_run_details order by start_time desc limit 5;
-- meteen testen (stuurt echt een melding naar de beheerders):  select club.dagsamenvatting();
-- terugdraaien: select cron.unschedule('mybtc-dagsamenvatting'); drop function if exists club.dagsamenvatting();
