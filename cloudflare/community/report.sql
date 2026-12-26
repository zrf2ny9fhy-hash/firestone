-- Developer report. Only aggregated rows leave D1, never credentials or owner IDs.
WITH facts AS (
  SELECT s.owner, s.updated,
    CASE
      WHEN e.key LIKE 'deck/Standard/%/all/game' THEN 'Standard'
      WHEN e.key LIKE 'deck/Wild/%/all/game' THEN 'Wild'
      WHEN e.key LIKE 'deck/Twist/%/all/game' THEN 'Twist'
      WHEN e.key LIKE 'arena/Arena/%/all/game' THEN 'Arena'
      WHEN e.key LIKE 'arena/Underground/%/all/game' THEN 'Underground'
      WHEN e.key LIKE 'bg/solo/all/%/place' THEN 'solo'
      WHEN e.key LIKE 'bg/duo/all/%/place' THEN 'duo'
    END AS mode,
    CASE WHEN e.key LIKE 'bg/%'
      THEN substr(e.key,instr(e.key,'/all/')+5,length(e.key)-instr(e.key,'/all/')-10)
      ELSE substr(e.key,instr(substr(e.key,instr(e.key,'/')+1),'/')+instr(e.key,'/')+1,
        instr(e.key,'/all/')-instr(substr(e.key,instr(e.key,'/')+1),'/')-instr(e.key,'/')-1)
    END AS subject,
    CASE WHEN e.key LIKE 'bg/%'
      THEN (SELECT sum(value) FROM json_each(e.value) WHERE key < json_array_length(e.value)/2)
      ELSE json_extract(e.value,'$[0]') END AS hits,
    CASE WHEN e.key LIKE 'bg/%'
      THEN (SELECT sum(value) FROM json_each(e.value))
      ELSE json_extract(e.value,'$[1]') END AS games
  FROM snapshots s, json_each(s.counters) e
  WHERE s.updated > unixepoch()-2592000 AND (e.key LIKE '%/all/game' OR e.key LIKE '%/place')
), groupset AS (
  SELECT mode,'' AS subject,count(DISTINCT owner) AS devices,sum(games) AS samples,
         CASE WHEN count(DISTINCT owner)>=3 THEN sum(hits) END AS hits,max(updated) AS stamp
    FROM facts WHERE mode IS NOT NULL GROUP BY mode
  UNION ALL
  SELECT mode,subject,count(DISTINCT owner),sum(games),sum(hits),max(updated)
    FROM facts WHERE mode IS NOT NULL GROUP BY mode,subject HAVING count(DISTINCT owner)>=3
)
SELECT * FROM groupset ORDER BY mode,subject='',samples DESC
