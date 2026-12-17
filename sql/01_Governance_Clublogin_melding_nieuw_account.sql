-- =====================================================================================================
-- 01_Governance_Clublogin_melding_nieuw_account.sql                          BTC Wemmel padelcommissie
-- (CLM, 17/12/2026, dag van de livegang) Gsm-melding naar de beheerders zodra een lid een account aanmaakt.
-- Geen impact op het lid:
--   - AFTER INSERT-trigger op club.accounts; elke fout wordt opgevangen, de registratie gaat altijd door
--   - club.meld() zelf: enkel naar wie meldingen aanzette; geen 2e melding binnen 2 minuten; max. 10 per dag
-- Tekst zonder naam (vergrendelscherm), met het aantal accounts t.o.v. het aantal leden.
-- Mag meermaals uitgevoerd worden.
-- =====================================================================================================
create or replace function club.meld_nieuw_account() returns trigger
language plpgsql security definer set search_path = '' as $$
declare b int; n int; t int;
begin
  begin
    n := (select count(*) from club.accounts);
    t := (select count(*) from club.v_lid);
    for b in select speler_id from club.rollen where rol = 'beheerder' and speler_id <> new.speler_id loop
      perform club.meld(b, 'nieuw_account', 'Nieuw account in MyBTC',
        'Een lid heeft zich geregistreerd. Nu ' || n || ' accounts op ' || t || ' leden.', 'beheer/#registraties');
    end loop;
  exception when others then
    raise warning 'melding nieuw account niet aangemaakt: %', sqlerrm;
  end;
  return null;
end $$;
revoke all on function club.meld_nieuw_account() from public, anon, authenticated;

drop trigger if exists meld_nieuw_account on club.accounts;
create trigger meld_nieuw_account after insert on club.accounts
  for each row execute function club.meld_nieuw_account();

-- terugdraaien:
-- drop trigger if exists meld_nieuw_account on club.accounts; drop function if exists club.meld_nieuw_account();
