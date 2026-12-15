-- =====================================================================
-- Vrijwilligers: meer mensen op een shift dan gevraagd (CLM, 15/12/2026)
-- "Soms doen mensen dat graag met 2." Een volle shift blijft zichtbaar als volzet,
-- maar inschrijven en toewijzen blijven mogelijk. Het aantal van een shift mag ook
-- lager gezet worden dan het aantal ingeschreven mensen.
-- Uitvoeren na 04_Tornooien_Vrijwilligers.sql. Mag meermaals lopen.
-- =====================================================================
begin;
do $do$
declare
  f text; d text;
  vol  text := E'  if club.vrw_bezet(p_shift) >= s.aantal then return jsonb_build_object(''fout'',''deze shift is al volzet''); end if;\n';
  meer text := E'    if coalesce(p_aantal,1) < club.vrw_bezet(p_id) then return jsonb_build_object(''fout'',''er staan al meer mensen op deze shift''); end if;\n';
begin
  foreach f in array array['public.club_vrw_inschrijven(text,bigint,text)', 'public.club_vrw_toewijzen(text,bigint,integer,boolean)',
                           'public.club_vrw_shift(text,bigint,integer,text,timestamp,timestamp,integer,text,boolean)'] loop
    d := pg_get_functiondef(f::regprocedure);
    if position(vol in d) > 0 or position(meer in d) > 0 then
      execute replace(replace(d, vol, ''), meer, '');
    end if;
  end loop;
end $do$;
commit;
