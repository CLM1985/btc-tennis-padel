-- =====================================================================================================
-- 01_Governance_Clublogin_geboortejaar_elit.sql                              BTC Wemmel padelcommissie
-- Beslissing R12 (CLM, 14/12/2026; vervangt de beslissing van 18/11/2026 "geen koppeling ledenanalyse ↔ speler_id"):
--   het Elit-partij-ID is hetzelfde nummer als speler_id (userId Tennis Vlaanderen): 981 van de 983 leden 2026.
--   Het geboortejaar uit ledenanalyse.lid_seizoen mag gekopieerd worden naar club.lid_gegevens,
--   ENKEL voor leden met een dubbele naam, als controlevraag bij het registreren.
-- Werking: zodra iemand met een dubbele naam zich registreert, worden ontbrekende geboortejaren van die
--   naamgenoten aangevuld (bron 'elit'). Manueel ingevulde waarden (bron 'beheer') blijven ongemoeid.
-- Vereist: 01_Governance_Clublogin_registratie.sql. Mag meermaals uitgevoerd worden.
-- =====================================================================================================

-- ------------------------------------------------------------------ 1. hulpfunctie (niet publiek)
create or replace function club.geboortejaar_uit_elit(p_ids int[]) returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  insert into club.lid_gegevens (speler_id, geboortejaar, bron, bijgewerkt)
  select e.partij_id, e.geboortejaar, 'elit', now()
    from (select distinct on (s.partij_id) s.partij_id, s.geboortejaar
            from ledenanalyse.lid_seizoen s
           where s.partij_id = any(p_ids) and s.geboortejaar is not null
           order by s.partij_id, s.seizoen desc) e
   -- enkel naamgenoten: minstens twee leden van het lopende lidjaar met dezelfde naam
   where club.naam_sleutel((select v.naam from club.v_lid v where v.speler_id = e.partij_id))
         in (select club.naam_sleutel(v.naam) from club.v_lid v group by 1 having count(*) > 1)
  on conflict (speler_id) do update set geboortejaar = excluded.geboortejaar, bron = 'elit', bijgewerkt = now()
   where club.lid_gegevens.geboortejaar is null;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function club.geboortejaar_uit_elit(int[]) from public, anon, authenticated;

-- ------------------------------------------------------------------ 2. registreren: aanvullen vóór de controle
create or replace function public.club_registreer(p_sleutel text, p_email text, p_wachtwoord text,
  p_geboortejaar int default null, p_website text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_ids int[] := club.lees_sleutel('registratie', p_sleutel); v_id int; v_email text := club.email_norm(p_email);
        v_gb int; v_min int; n int;
begin
  if coalesce(p_website,'') <> '' then return jsonb_build_object('fout','aanvraag geweigerd'); end if;
  if v_ids is null then return jsonb_build_object('fout','je sessie is verlopen; zoek je naam opnieuw'); end if;
  if not club.email_geldig(v_email) then return jsonb_build_object('fout','geen geldig e-mailadres'); end if;
  if length(coalesce(p_wachtwoord,'')) < 10 then return jsonb_build_object('fout','het wachtwoord moet minstens 10 tekens hebben'); end if;

  if array_length(v_ids, 1) = 1 then
    v_id := v_ids[1];
  else
    if p_geboortejaar is null then return jsonb_build_object('fout','vul je geboortejaar in'); end if;
    perform club.geboortejaar_uit_elit(v_ids);   -- ontbrekende geboortejaren aanvullen uit Elit (beslissing R12)
    select count(*), min(g.speler_id) into n, v_id
      from club.lid_gegevens g where g.speler_id = any(v_ids) and g.geboortejaar = p_geboortejaar;
    if n <> 1 then
      insert into club.registratie_meldingen (soort, speler_ids, email, bericht)
      values ('dubbele naam', v_ids, v_email, 'opgegeven geboortejaar ' || p_geboortejaar);
      delete from club.registratie_sleutels where token_hash = encode(extensions.digest(p_sleutel,'sha256'),'hex');
      return jsonb_build_object('status','nagekeken');
    end if;
  end if;

  if not exists (select 1 from club.v_lid where speler_id = v_id) then
    return jsonb_build_object('fout','je bent geen lid meer van BTC Wemmel');
  end if;
  if exists (select 1 from club.accounts where speler_id = v_id) then
    return jsonb_build_object('status','in_gebruik');
  end if;

  -- leeftijdsgrens (enkel als ingesteld en het geboortejaar gekend is)
  select min_leeftijd into v_min from club.registratie_instelling where id = 1;
  select geboortejaar into v_gb from club.lid_gegevens where speler_id = v_id;
  if v_min is not null and v_gb is not null
     and extract(year from now() at time zone 'Europe/Brussels')::int - v_gb < v_min then
    insert into club.registratie_meldingen (soort, speler_ids, email, bericht)
    values ('leeftijd', array[v_id], v_email, 'jonger dan ' || v_min);
    return jsonb_build_object('status','nagekeken');
  end if;

  insert into club.accounts (speler_id, email, wachtwoord_hash, herkomst)
  values (v_id, v_email, extensions.crypt(p_wachtwoord, extensions.gen_salt('bf', 10)), 'registratie');
  delete from club.registratie_sleutels where token_hash = encode(extensions.digest(p_sleutel,'sha256'),'hex');
  insert into club.logboek (door, actie, speler_id, detail) values (v_id, 'geregistreerd', v_id, null);
  return jsonb_build_object('status','actief','token', club.maak_sessie(v_id));
end $$;

-- ------------------------------------------------------------------ 3. eenmalig: huidige naamgenoten aanvullen
select club.geboortejaar_uit_elit(array_agg(v.speler_id)) as aangevuld
  from club.v_lid v
 where club.naam_sleutel(v.naam) in (select club.naam_sleutel(naam) from club.v_lid group by 1 having count(*) > 1);

-- ------------------------------------------------------------------ terugdraaien
-- club_registreer uit 01_Governance_Clublogin_registratie.sql opnieuw uitvoeren; daarna:
-- drop function club.geboortejaar_uit_elit(int[]);
