SELECT substr(s.owner,1,20) AS contributor,e.key AS sample,e.value AS payload
FROM training s, json_each(s.counters) e
WHERE s.updated > unixepoch()-2592000 AND s.owner > '' AND
  (substr(s.owner,1,20)||e.key) > 'CURSOR'
ORDER BY contributor, sample LIMIT 100
