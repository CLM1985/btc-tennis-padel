-- =====================================================================================================
-- 01_Governance_Clublogin_wachtwoord_vergeten.sql                            BTC Wemmel padelcommissie
-- "Wachtwoord vergeten?" op de startpagina (optie C, beslist 14/12/2026): zonder automatische mail.
--   1. Het lid vult zijn e-mailadres in. Antwoord is ALTIJD hetzelfde (geen verklikker of een adres gekend is).
--   2. Enkel als het adres bij een actief account hoort: melding 'wachtwoord vergeten' in Beheer → Registraties.
--   3. De beheerder klikt "Link maken": de wachtwoordlink (24 u, één keer) staat klaar in een mail naar het lid.
--   4. Zodra de beheerder een link maakt, sluit de melding vanzelf.
-- Vereist: 01_Governance_Clublogin_registratie.sql. Mag meermaals uitgevoerd worden.
-- =====================================================================================================

-- ------------------------------------------------------------------ 1. publiek: aanvraag
create or replace function public.club_wachtwoord_vergeten(p_email text, p_website text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_email text := club.email_norm(p_email); v_ids int[];
begin
  if not club.email_geldig(v_email) then return jsonb_build_object('fout','vul een geldig e-mailadres in'); end if;
  if nullif(btrim(coalesce(p_website,'')), '') is not null then return jsonb_build_object('ok', true); end if;  -- honeypot
  if club.te_veel_pogingen() then return jsonb_build_object('fout','te veel pogingen; probeer later opnieuw'); end if;
  select array_agg(a.speler_id order by a.speler_id) into v_ids
    from club.accounts a
   where a.email = v_email and exists (select 1 from club.v_lid v where v.speler_id = a.speler_id);
  -- Enkel gekende adressen, en geen tweede open melding voor hetzelfde adres
  if v_ids is not null and not exists (select 1 from club.registratie_meldingen
                                         where soort = 'wachtwoord vergeten' and email = v_email and afgehandeld_op is null) then
    insert into club.registratie_meldingen (soort, speler_ids, email) values ('wachtwoord vergeten', v_ids, v_email);
    insert into club.logboek (door, actie, speler_id, detail) values (v_ids[1], 'wachtwoord vergeten gemeld', v_ids[1], null);
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- ------------------------------------------------------------------ 2. beheer: link maken sluit de melding
create or replace function public.club_beheer_wachtwoord_link(p_token text, p_speler int)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me int := club.sessie(p_token); v_link text := encode(extensions.gen_random_bytes(24),'hex');
begin
  if me is null or not club.heeft(me, array['beheerder']) then return jsonb_build_object('fout','enkel voor beheerders'); end if;
  if not exists (select 1 from club.v_lid where speler_id = p_speler) then return jsonb_build_object('fout','geen lid in het lopende lidjaar'); end if;
  update club.wachtwoord_links set verloopt = now() where speler_id = p_speler and gebruikt_op is null and verloopt > now();
  insert into club.wachtwoord_links (token_hash, speler_id, gemaakt_door, verloopt)
  values (encode(extensions.digest(v_link,'sha256'),'hex'), p_speler, me, now() + interval '24 hours');
  update club.registratie_meldingen set afgehandeld_door = me, afgehandeld_op = now()
   where soort = 'wachtwoord vergeten' and afgehandeld_op is null and p_speler = any(speler_ids);
  insert into club.logboek (door, actie, speler_id, detail) values (me, 'wachtwoordlink gemaakt', p_speler, null);
  return jsonb_build_object('naam', club.naam(p_speler), 'link', v_link,
    'email', (select email from club.accounts where speler_id = p_speler),
    'heeft_account', exists (select 1 from club.accounts where speler_id = p_speler));
exception when others then return jsonb_build_object('fout', sqlerrm);
end $$;

-- ------------------------------------------------------------------ 3. rechten
revoke all on function public.club_wachtwoord_vergeten(text,text) from public;
grant execute on function public.club_wachtwoord_vergeten(text,text) to anon, authenticated;
revoke all on function public.club_beheer_wachtwoord_link(text,int) from public;
grant execute on function public.club_beheer_wachtwoord_link(text,int) to anon, authenticated;

-- ------------------------------------------------------------------ terugdraaien
-- drop function public.club_wachtwoord_vergeten(text,text);
-- (club_beheer_wachtwoord_link: de versie uit 01_Governance_Clublogin_registratie.sql opnieuw uitvoeren)
