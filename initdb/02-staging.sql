-- ================================================================
-- ÉTAPE 1 - CRÉATION DE LA TABLE DE STAGING SIGNALEMENT
-- ================================================================

BEGIN;

DROP TABLE IF EXISTS stg_signalements CASCADE;

CREATE TABLE stg_signalements (
    stg_id SERIAL PRIMARY KEY,
    date TEXT,
    signale_par TEXT,
    id_mobilier INT,
    objet TEXT,
    description TEXT,
    urgence TEXT,
    statut TEXT
);

-- ================================================================
-- ÉTAPE 2 - IMPORT CSV DANS LE STAGING
-- ================================================================

COPY stg_signalements (
    date,
    signale_par,
    objet,
    description,
    urgence,
    statut
)
FROM '/docker-data/signalements.csv'
WITH (
        FORMAT csv,
        HEADER true,
        DELIMITER ';',
        ENCODING 'UTF8'
    );

-- ================================================================
-- ÉTAPE 3 - NETTOYAGE ET STANDARDISATION
-- ================================================================

UPDATE stg_signalements
SET
    date = TRIM(date),
    signale_par = TRIM(signale_par),
    objet = TRIM(objet),
    description = TRIM(description),
    urgence = TRIM(urgence),
    statut = TRIM(statut);

UPDATE stg_signalements
SET
    signale_par = CASE LOWER(TRIM(signale_par))
        WHEN 'M. Keller' THEN 'Mme Keller'
        WHEN 'M. Pereira' THEN 'Mme Pereira'
        WHEN 'un passant' THEN 'Passant'
        WHEN 'un habitant' THEN 'Habitant'
        WHEN 'habitant du quartier' THEN 'Habitant quartier'
        ELSE COALESCE(
            INITCAP(TRIM(signale_par)),
            NULL
        )
    END
WHERE
    signale_par IS NOT NULL;

UPDATE stg_signalements
SET
    objet = CASE LOWER(TRIM(objet))
        WHEN 'banc' THEN 'Banc'
        WHEN 'banc public' THEN 'Banc'
        WHEN 'le banc' THEN 'Banc'
        WHEN 'le Banc' THEN 'Banc'
        ELSE COALESCE(INITCAP(TRIM(objet)), NULL)
    END
WHERE
    objet IS NOT NULL;

-- on garde que les données de type objet 'Banc'
DELETE FROM stg_signalements
WHERE
    objet NOT LIKE '%banc%'
    AND objet NOT LIKE '%Banc%';

-- Créer une table temporaire avec l'extraction propre
CREATE TABLE stg_signalements_parsed AS
SELECT
    s.*,
    -- Extraction du type de mobilier
    CASE
    -- "Le Banc Public Devant..." -> "Banc"
        WHEN s.objet ~* '^Le .* (Public|Devant|Près)' THEN TRIM(
            REGEXP_REPLACE(
                REGEXP_REPLACE(s.objet, '^Le ', '', 'i'),
                ' (Public|Devant|Près).*$',
                '',
                'i'
            )
        )
        -- "Banc Public Près De..." -> "Banc"
        WHEN s.objet ~* '^[A-Za-z]+ Public (Près|Devant)' THEN TRIM(
            SPLIT_PART(s.objet, ' Public', 1)
        )
        -- "Banc Près De..." -> "Banc"
        WHEN s.objet ~* '^[A-Za-z]+ (Près|Devant)' THEN TRIM(
            REGEXP_REPLACE(
                s.objet,
                ' (Près|Devant).*$',
                '',
                'i'
            )
        )
        -- "Banc Place De..." -> "Banc" (cas par défaut)
        ELSE TRIM(SPLIT_PART(s.objet, ' ', 1))
    END as type_mobilier_clean,
    -- Extraction du lieu
    CASE
    -- "... Devant Chemin De Maillefer" -> "Chemin De Maillefer"
        WHEN s.objet ~* 'Devant ' THEN TRIM(
            REGEXP_REPLACE(
                s.objet,
                '^.*Devant ',
                '',
                'i'
            )
        )
        -- "... Près De Y-Parc" -> "Y-Parc"
        WHEN s.objet ~* 'Près De ' THEN TRIM(
            REGEXP_REPLACE(
                s.objet,
                '^.*Près De ',
                '',
                'i'
            )
        )
        --"Banc Place De La Gare" -> "Place De La Gare"
        ELSE TRIM(
            REGEXP_REPLACE(
                s.objet,
                '^(Le |La |L'')?[A-Za-z]+ (Public )?',
                '',
                'i'
            )
        )
    END as type_lieu_clean
FROM stg_signalements s;

-- ================================================================
-- ÉTAPE 1 - CRÉATION DE LA TABLE DE STAGING INVENTAIRE
-- ================================================================

DROP TABLE IF EXISTS stg_inventaire CASCADE;

CREATE TABLE stg_inventaire (
    stg_id SERIAL PRIMARY KEY,
    id TEXT,
    type TEXT,
    materiau TEXT,
    lieu TEXT,
    latitude TEXT,
    longitude TEXT,
    date_installation TEXT,
    etat TEXT,
    remarques TEXT
);

-- ================================================================
-- ÉTAPE 2 - IMPORT CSV DANS LE STAGING
-- ================================================================

COPY stg_inventaire (
    id,
    type,
    materiau,
    lieu,
    latitude,
    longitude,
    date_installation,
    etat,
    remarques
)
FROM '/docker-data/inventaire_mobilier_clean.csv'
WITH (
        FORMAT csv,
        HEADER true,
        DELIMITER ';',
        ENCODING 'UTF8'
    );

-- ================================================================
-- ÉTAPE 3 - NETTOYAGE ET STANDARDISATION
-- ================================================================

UPDATE stg_inventaire
SET
    id = TRIM(id),
    type = TRIM(type),
    materiau = TRIM(materiau),
    lieu = TRIM(lieu),
    latitude = TRIM(latitude),
    longitude = TRIM(longitude),
    date_installation = TRIM(date_installation),
    etat = TRIM(etat),
    remarques = TRIM(remarques);

UPDATE stg_inventaire
SET
    type = CASE LOWER(TRIM(type))
        WHEN 'banc' THEN 'Banc'
        WHEN 'banc public' THEN 'Banc'
        ELSE COALESCE(INITCAP(TRIM(type)), NULL)
    END
WHERE
    type IS NOT NULL;

-- on garde que les données des banc
DELETE FROM stg_inventaire WHERE type != 'Banc';

UPDATE stg_inventaire
SET
    materiau = CASE LOWER(TRIM(materiau))
        WHEN 'bois' THEN 'Bois'
        WHEN 'métal' THEN 'Métal'
        WHEN 'metal' THEN 'Métal'
        ELSE COALESCE(materiau, NULL)
    END
WHERE
    materiau IS NOT NULL;

-- ----------------------------------------------------------------
-- ÉTAPE 2 - FORMAT DD.MM.YYYY  ->  YYYY-MM-DD
-- ----------------------------------------------------------------

UPDATE stg_inventaire
SET
    date_installation = CONCAT(
        SPLIT_PART(date_installation, '.', 3),
        '-', -- YYYY
        SPLIT_PART(date_installation, '.', 2),
        '-', -- MM
        SPLIT_PART(date_installation, '.', 1) -- DD
    )
WHERE
    date_installation LIKE '__.__.____';

-- ----------------------------------------------------------------
-- ÉTAPE 3 - FORMAT YYYY seul  ->  YYYY-01-01
-- ----------------------------------------------------------------

UPDATE stg_inventaire
SET
    date_installation = CONCAT(date_installation, '-01-01')
WHERE
    date_installation LIKE '____' -- wildcard : 4 caractères
    AND date_installation NOT LIKE '%-%';
-- exclut tout ce qui contient un tiret

-- ----------------------------------------------------------------
-- ÉTAPE 5 - FORMAT 'Janvier YYYY'  ->  YYYY-MM-01
-- ----------------------------------------------------------------

-- janvier
UPDATE stg_inventaire
SET
    date_installation = CONCAT(
        SPLIT_PART(
            TRIM(date_installation),
            ' ',
            2
        ),
        '-01-01'
    )
WHERE
    LOWER(TRIM(date_installation)) LIKE 'janvier %';

-- février
UPDATE stg_inventaire
SET
    date_installation = CONCAT(
        SPLIT_PART(
            TRIM(date_installation),
            ' ',
            2
        ),
        '-02-01'
    )
WHERE
    LOWER(TRIM(date_installation)) LIKE 'f_vrier %';

-- mars
UPDATE stg_inventaire
SET
    date_installation = CONCAT(
        SPLIT_PART(
            TRIM(date_installation),
            ' ',
            2
        ),
        '-03-01'
    )
WHERE
    LOWER(TRIM(date_installation)) LIKE 'mars %';

-- avril
UPDATE stg_inventaire
SET
    date_installation = CONCAT(
        SPLIT_PART(
            TRIM(date_installation),
            ' ',
            2
        ),
        '-04-01'
    )
WHERE
    LOWER(TRIM(date_installation)) LIKE 'avril %';

-- mai
UPDATE stg_inventaire
SET
    date_installation = CONCAT(
        SPLIT_PART(
            TRIM(date_installation),
            ' ',
            2
        ),
        '-05-01'
    )
WHERE
    LOWER(TRIM(date_installation)) LIKE 'mai %';

-- juin
UPDATE stg_inventaire
SET
    date_installation = CONCAT(
        SPLIT_PART(
            TRIM(date_installation),
            ' ',
            2
        ),
        '-06-01'
    )
WHERE
    LOWER(TRIM(date_installation)) LIKE 'juin %';

-- juillet
UPDATE stg_inventaire
SET
    date_installation = CONCAT(
        SPLIT_PART(
            TRIM(date_installation),
            ' ',
            2
        ),
        '-07-01'
    )
WHERE
    LOWER(TRIM(date_installation)) LIKE 'juillet %';

-- août 
UPDATE stg_inventaire
SET
    date_installation = CONCAT(
        SPLIT_PART(
            TRIM(date_installation),
            ' ',
            2
        ),
        '-08-01'
    )
WHERE
    LOWER(TRIM(date_installation)) LIKE 'ao_t %';

-- septembre
UPDATE stg_inventaire
SET
    date_installation = CONCAT(
        SPLIT_PART(
            TRIM(date_installation),
            ' ',
            2
        ),
        '-09-01'
    )
WHERE
    LOWER(TRIM(date_installation)) LIKE 'septembre %';

-- octobre
UPDATE stg_inventaire
SET
    date_installation = CONCAT(
        SPLIT_PART(
            TRIM(date_installation),
            ' ',
            2
        ),
        '-10-01'
    )
WHERE
    LOWER(TRIM(date_installation)) LIKE 'octobre %';

-- novembre
UPDATE stg_inventaire
SET
    date_installation = CONCAT(
        SPLIT_PART(
            TRIM(date_installation),
            ' ',
            2
        ),
        '-11-01'
    )
WHERE
    LOWER(TRIM(date_installation)) LIKE 'novembre %';

-- décembre
UPDATE stg_inventaire
SET
    date_installation = CONCAT(
        SPLIT_PART(
            TRIM(date_installation),
            ' ',
            2
        ),
        '-12-01'
    )
WHERE
    LOWER(TRIM(date_installation)) LIKE 'd_cembre %';

-- ================================================================
-- ÉTAPE 1 - CRÉATION DE LA TABLE DE STAGING INTERVENTION
-- ================================================================

DROP TABLE IF EXISTS stg_intervention CASCADE;

CREATE TABLE stg_intervention (
    stg_id SERIAL PRIMARY KEY,
    date TEXT,
    objet TEXT,
    type_intervention TEXT,
    technicien TEXT,
    duree TEXT,
    cout_materiel TEXT,
    remarques TEXT
);

-- ================================================================
-- ÉTAPE 2 - IMPORT CSV DANS LE STAGING
-- ================================================================

COPY stg_intervention (
    date,
    objet,
    type_intervention,
    technicien,
    duree,
    cout_materiel,
    remarques
)
FROM '/docker-data/interventions.csv'
WITH (
        FORMAT csv,
        HEADER true,
        DELIMITER ';',
        ENCODING 'UTF8'
    );

-- ================================================================
-- ÉTAPE 3 - NETTOYAGE ET STANDARDISATION
-- ================================================================

UPDATE stg_intervention
SET
    date = TRIM(date),
    objet = TRIM(objet),
    type_intervention = TRIM(type_intervention),
    technicien = TRIM(technicien),
    duree = TRIM(duree),
    cout_materiel = TRIM(cout_materiel),
    remarques = TRIM(remarques);

-- on garde que les données des banc
DELETE FROM stg_intervention
WHERE
    objet NOT LIKE '%banc%'
    AND objet NOT LIKE '%Banc%';

UPDATE stg_intervention
SET
    objet = CASE
        WHEN LOWER(objet) LIKE 'banc public%' THEN 'Banc ' || INITCAP(
            SUBSTRING(
                objet
                FROM 12
            )
        )
        WHEN LOWER(objet) LIKE 'banc%' THEN 'Banc ' || INITCAP(
            SUBSTRING(
                objet
                FROM 5
            )
        )
        ELSE COALESCE(INITCAP(objet), NULL)
    END;

UPDATE stg_intervention
SET
    type_intervention = COALESCE(
        INITCAP(TRIM(type_intervention)),
        NULL
    );

UPDATE stg_intervention
SET
    technicien = CASE LOWER(technicien)
        WHEN 'jm' THEN 'Bonvin Jean-Marc'
        WHEN 'jean-marc' THEN 'Bonvin Jean-Marc'
        WHEN 'jean-marc bonvin' THEN 'Bonvin Jean-Marc'
        WHEN 'p. alves' THEN 'Alves Pedro'
        WHEN 'pedro' THEN 'Alves Pedro'
        ELSE COALESCE(INITCAP(technicien), NULL)
    END;

-- ----------------------------------------------------------------
-- ÉTAPE 2 - FORMAT DD.MM.YYYY  ->  YYYY-MM-DD
-- ----------------------------------------------------------------

UPDATE stg_intervention
SET
    date = CONCAT(
        SPLIT_PART(date, '.', 3),
        '-', -- YYYY
        SPLIT_PART(date, '.', 2),
        '-', -- MM
        SPLIT_PART(date, '.', 1) -- DD
    )
WHERE
    date LIKE '__.__.____';

-- ----------------------------------------------------------------
-- ÉTAPE 2 - FORMAT durée
-- 1h -> 1
-- 30min -> 0,5
-- 2h30 -> 2,5
-- ----------------------------------------------------------------
UPDATE stg_intervention
SET
    duree = CASE LOWER(duree)
        WHEN '30 min' THEN '0,5'
        WHEN '1h30' THEN '1,5'
        WHEN '3h' THEN '3'
        WHEN '2h' THEN '2'
        WHEN '1h' THEN '1'
        WHEN 'une matinée' THEN '4'
        WHEN 'une journée' THEN '8'
        ELSE COALESCE(INITCAP(duree), NULL)
    END;

-- ----------------------------------------------------------------
-- ÉTAPE 2 - FORMAT cout_materiel
-- CHF 120.- -> 120,00
-- 120.- -> 120,00
-- ----------------------------------------------------------------

UPDATE stg_intervention
SET
    cout_materiel = CASE
        WHEN LOWER(cout_materiel) IN ('gratuit', 'garantie') THEN '0'
        ELSE TRIM(
            REPLACE(
                REPLACE(
                    UPPER(cout_materiel),
                    'CHF',
                    ''
                ),
                '.-',
                ''
            )
        )
    END
WHERE
    cout_materiel IS NOT NULL;

-- Créer une table temporaire avec l'extraction propre
CREATE TABLE stg_intervention_parsed AS
SELECT
    s.*,
    -- Extraction du type de mobilier
    CASE
    -- "Le Banc Public Devant..." -> "Banc"
        WHEN s.objet ~* '^Le .* (Public|Devant|Près)' THEN TRIM(
            REGEXP_REPLACE(
                REGEXP_REPLACE(s.objet, '^Le ', '', 'i'),
                ' (Public|Devant|Près).*$',
                '',
                'i'
            )
        )
        -- "Banc Public Près De..." -> "Banc"
        WHEN s.objet ~* '^[A-Za-z]+ Public (Près|Devant)' THEN TRIM(
            SPLIT_PART(s.objet, ' Public', 1)
        )
        -- "Banc Près De..." -> "Banc"
        WHEN s.objet ~* '^[A-Za-z]+ (Près|Devant)' THEN TRIM(
            REGEXP_REPLACE(
                s.objet,
                ' (Près|Devant).*$',
                '',
                'i'
            )
        )
        -- "Banc Place De..." -> "Banc" (cas par défaut)
        ELSE TRIM(SPLIT_PART(s.objet, ' ', 1))
    END as type_mobilier_clean,
    -- Extraction du lieu
    CASE
    -- "... Devant Chemin De Maillefer" -> "Chemin De Maillefer"
        WHEN s.objet ~* 'Devant ' THEN TRIM(
            REGEXP_REPLACE(
                s.objet,
                '^.*Devant ',
                '',
                'i'
            )
        )
        -- "... Près De Y-Parc" -> "Y-Parc"
        WHEN s.objet ~* 'Près De ' THEN TRIM(
            REGEXP_REPLACE(
                s.objet,
                '^.*Près De ',
                '',
                'i'
            )
        )
        --"Banc Place De La Gare" -> "Place De La Gare"
        ELSE TRIM(
            REGEXP_REPLACE(
                s.objet,
                '^(Le |La |L'')?[A-Za-z]+ (Public )?',
                '',
                'i'
            )
        )
    END as type_lieu_clean
FROM stg_intervention s;

COMMIT;