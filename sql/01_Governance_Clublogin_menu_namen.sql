-- =====================================================================
-- Clublogin - namen in de zichtbaarheidsmatrix na de splitsing van de lessenpagina (10/12/2026).
-- OPTIONEEL. De app werkt ook zonder dit script: het wijzigt enkel de naam die Beheer > Zichtbaarheid toont.
-- Sleutels, rollen, vinkjes en vrijgave blijven ongewijzigd. Uit te voeren door de beheerder in de SQL Editor.
-- =====================================================================
begin;

update club.menu set naam = 'Lesgeven (Clubwerking)'        where sleutel = 'lessen.trainer';
update club.menu set naam = 'Lessen opvolgen (Clubwerking)' where sleutel = 'lessen.overzicht';

insert into club.logboek (door, actie, detail)
values (1330742, 'menu hernoemd', 'lessen.trainer > Lesgeven; lessen.overzicht > Lessen opvolgen');

-- Controle: verwacht 2 rijen met de nieuwe naam
select sleutel, ouder, naam from club.menu where sleutel in ('lessen.trainer', 'lessen.overzicht');

commit;
