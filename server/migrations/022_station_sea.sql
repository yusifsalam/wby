-- Stations at sea: lighthouses, skerries and outer islands, plus exposed capes
-- and archipelago islands. The leaderboard leaves them out. Harbors on the
-- mainland and lake islets count as land.
ALTER TABLE stations ADD COLUMN IF NOT EXISTS sea BOOLEAN NOT NULL DEFAULT false;

UPDATE stations SET sea = true WHERE fmisid IN (
    101039, -- Loviisa Orrengrund
    101481, -- Maalahti Strömmingsbådan
    101673, -- Kalajoki Ulkokalla
    101256, -- Kaskinen Sälgrund
    100919, -- Hammarland Märket
    101783, -- Kemi I majakka
    100932, -- Hanko Russarö
    100945, -- Kemiönsaari Vänö
    100997, -- Kirkkonummi Mäkiluoto
    100996, -- Helsinki Harmaja
    101661, -- Kokkola Tankar
    101479, -- Korsnäs Bredskäret
    101042, -- Kotka Haapasaari
    101030, -- Kotka Rankki
    101059, -- Kustavi Isokari
    100969, -- Inkoo Bågaskär
    100909, -- Lemland Nyhamn
    101464, -- Mustasaari Valassaaret
    100908, -- Parainen Utö
    101660, -- Pietarsaari Kallan
    101022, -- Porvoo Kalbådagrund
    101775, -- Raahe Nahkiainen
    101061, -- Rauma Kylmäpihlaja
    105392, -- Sipoo Itätoukki
    101784, -- Hailuoto Marjaniemi
    101846, -- Kemi Ajos
    101267, -- Pori Tahkoluoto satama
    100946, -- Hanko Tulliniemi
    100928, -- Kumlinge kirkonkylä
    100924, -- Parainen Fagerholm
    100947, -- Turku Rajakari
    101023  -- Porvoo Emäsalo
);
