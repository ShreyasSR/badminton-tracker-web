#!/bin/zsh
# Run browser tests against the local stack: tests/local/run.sh <dir with tests> e2e2 e2e4 ...
R=${0:A:h}; T=$1; shift
C=$(docker ps --format '{{.Names}}' | grep supabase_db | head -1)
q() { docker exec -i $C psql -U postgres -d postgres -q -v ON_ERROR_STOP=1 >/dev/null 2>&1 < $1 }
for t in "$@"; do
  q $T/final_cleanup.sql; q $T/setup.sql
  (cd $T && timeout 280 node -r $R/use-local.js $t.js > $t.out 2>&1)
  echo "$t: $(grep -c '^ok' $T/$t.out) ok; $(grep -E 'FAILED|TIMEOUT|Error' $T/$t.out | head -1 | cut -c1-230)"
done
q $T/final_cleanup.sql
