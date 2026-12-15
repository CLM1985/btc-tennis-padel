-- Vrijwilligers: taak "Onthaal, ballen en uitslagen" heet voortaan "Assistent(en)" (CLM, 15/12/2026).
-- Enkel de naam verandert; code, omschrijving en shifts blijven.
update club.vrw_taken set naam = 'Assistent(en)' where code = 'onthaal';
