#!/bin/zsh
# Browser tests against the local stack.  tests/local/run.sh            (all)
#                                        tests/local/run.sh e2e2 e2e4  (some)
# e2e12 (voice) also starts the voice function and needs GEMINI_API_KEY in voice/.env.
R=${0:A:h}; ROOT=${R:h:h}; T=$ROOT/tests/e2e; OUT=$(mktemp -d)
[[ -d $ROOT/tests/node_modules ]] || (cd $ROOT/tests && npm install --silent)
export NODE_PATH=$ROOT/tests/node_modules
C=$(docker ps --format '{{.Names}}' | grep supabase_db | head -1)
[[ -n $C ]] || { echo "local stack is not running: supabase start"; exit 1 }
q() { docker exec -i $C psql -U postgres -d postgres -q -v ON_ERROR_STOP=1 >/dev/null < $1 }
TESTS=($@); [[ $# -gt 0 ]] || TESTS=($T/e2e*.js(on:t:r))
failed=0
for t in $TESTS; do
  q $T/cleanup.sql
  if [[ $t == e2e12 ]]; then
    ENVF=$(mktemp); grep -E '^GEMINI_API_KEY=' $ROOT/voice/.env > $ENVF
    echo "APP_PUBLISHABLE_KEY=$(cd $ROOT && supabase status -o env 2>/dev/null | sed -n 's/^PUBLISHABLE_KEY="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p')" >> $ENVF
    (cd $ROOT && exec supabase functions serve --env-file $ENVF --no-verify-jwt) > $OUT/serve.log 2>&1 & SP=$!; sleep 12
    q $T/setup_voice.sql
  else q $T/setup.sql; fi
  (cd $T && timeout 280 node -r $R/use-local.js $t.js > $OUT/$t.out 2>&1) || failed=1
  [[ $t == e2e12 ]] && { kill $SP; rm -f $ENVF }
  echo "$t: $(grep -c '^ok' $OUT/$t.out) ok; $(grep -E 'FAILED|TIMEOUT|Error' $OUT/$t.out | head -1 | cut -c1-230)"
done
q $T/cleanup.sql
# the preview shares this database: put its test logins and running sample sessions back
q $T/setup.sql; q $R/seed.sql
echo "output in $OUT"
exit $failed
