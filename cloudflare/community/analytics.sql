SELECT e.key AS dimension, COUNT(DISTINCT s.owner) AS devices,
       SUM(json_extract(e.value,'$[0]')) AS hits,
       SUM(json_extract(e.value,'$[1]')) AS samples,
       MAX(s.updated) AS stamp
FROM analytics s, json_each(s.counters) e
WHERE s.updated > unixepoch()-2592000
GROUP BY e.key HAVING COUNT(DISTINCT s.owner) >= 3
ORDER BY samples DESC, dimension LIMIT 10000
