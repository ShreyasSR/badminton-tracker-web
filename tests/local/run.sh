#!/bin/zsh
# Browser tests against the local stack.  tests/local/run.sh            (all)
#                                        tests/local/run.sh e2e2 e2e4  (some)
#                                        JOBS=1 tests/local/run.sh     (number of parallel workers, default 4)
# Each worker has its own copy of the local database and its own API (PostgREST) container.
# e2e12 (voice) runs on the main stack: it starts the voice function and needs GEMINI_API_KEY in voice/.env.
R=${0:A:h}; ROOT=${R:h:h}; T=$ROOT/tests/e2e; OUT=$(mktemp -d)
[[ -d $ROOT/tests/node_modules ]] || (cd $ROOT/tests && npm install --silent)
export NODE_PATH=$ROOT/tests/node_modules
C=$(docker ps --format '{{.Names}}' | grep supabase_db | head -1)
[[ -n $C ]] || { echo "local stack is not running: supabase start"; exit 1 }
REST=${C/supabase_db_/supabase_rest_}
# one run at a time: runs share the main database and the worker names
LOCK=/tmp/$C.tests.lock
if ! mkdir $LOCK 2>/dev/null; then
  pid=$(cat $LOCK/pid 2>/dev/null)
  if [[ -z $pid ]] || kill -0 $pid 2>/dev/null; then
    echo "another test run is in progress (pid ${pid:-unknown}); if not, remove $LOCK"; exit 1
  fi
  rm -f $LOCK/pid # left behind by a run that was killed
fi
echo $$ > $LOCK/pid
q() { docker exec -i $C psql -U postgres -d ${2:-postgres} -q -v ON_ERROR_STOP=1 >/dev/null < $1 }
TESTS=($@); [[ $# -gt 0 ]] || TESTS=($T/e2e*.js(on:t:r))
POOL=(${TESTS:#e2e12})
# slowest first, so that no worker is left finishing a long one on its own
SLOW=(e2e4 e2e2); POOL=(${SLOW:*POOL} ${POOL:|SLOW})
JOBS=${JOBS:-4}; (( JOBS > $#POOL )) && JOBS=$#POOL

stop_workers() {
  for i in {1..$JOBS}; do
    (( JOBS )) || break
    docker rm -f bt_test_rest_$i >/dev/null 2>&1
    docker exec $C dropdb -U supabase_admin --if-exists --force bt_test_$i
  done
}
trap 'stop_workers; rm -rf $LOCK' EXIT
trap 'exit 130' INT TERM

start_worker() {
  local db=bt_test_$1 name=bt_test_rest_$1 envf=$OUT/rest$1.env
  docker rm -f $name >/dev/null 2>&1
  docker exec $C dropdb -U supabase_admin --if-exists --force $db &&
  docker exec $C createdb -U supabase_admin -T template0 $db &&
  docker exec -i $C psql -U supabase_admin -d $db -q -v ON_ERROR_STOP=1 >/dev/null < $OUT/db.sql || return 1
  docker inspect $REST --format '{{range .Config.Env}}{{println .}}{{end}}' | sed -E "s#^(PGRST_DB_URI=.*)/postgres\$#\1/$db#" > $envf
  docker run -d --name $name --network $(docker inspect $REST --format '{{.HostConfig.NetworkMode}}') \
    --env-file $envf -p 127.0.0.1::3000 $(docker inspect $REST --format '{{.Config.Image}}') >/dev/null || return 1
  rm -f $envf
  local url=http://$(docker port $name 3000 | head -1)
  for n in {1..100}; do curl -sf -o /dev/null $url/ && { echo $url > $OUT/url$1; return 0 }; sleep 0.2; done
  docker logs $name | tail -5; return 1
}

run_test() {  # test [database api-url]
  local t=$1 db=${2:-postgres}
  q $T/cleanup.sql $db
  if [[ $t == e2e12 ]]; then q $T/setup_voice.sql; else q $T/setup.sql $db; fi
  (cd $T && TEST_DB=$db TEST_REST_URL=$3 timeout 280 node -r $R/use-local.js $t.js > $OUT/$t.out 2>&1) || touch $OUT/failed
  echo "$t: $(grep -c '^ok' $OUT/$t.out) ok; $(grep -E 'FAILED|TIMEOUT|Error' $OUT/$t.out | head -1 | cut -c1-230)"
}

worker() {
  # mkdir succeeds for one worker only, which is how a test gets claimed
  for t in $POOL; do
    mkdir $OUT/claim-$t 2>/dev/null && run_test $t bt_test_$1 $(<$OUT/url$1)
  done
}

voice() {
  local envf=$(mktemp) sp
  grep -E '^GEMINI_API_KEY=' $ROOT/voice/.env > $envf
  echo "APP_PUBLISHABLE_KEY=$(cd $ROOT && supabase status -o env 2>/dev/null | sed -n 's/^PUBLISHABLE_KEY="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p')" >> $envf
  (cd $ROOT && exec supabase functions serve --env-file $envf --no-verify-jwt) > $OUT/serve.log 2>&1 & sp=$!; sleep 12
  run_test e2e12
  kill $sp; rm -f $envf
}

q $T/cleanup.sql
if (( JOBS )); then
  # pg_cron can only be installed in the main database
  docker exec $C pg_dump -U supabase_admin -d postgres --exclude-extension=pg_cron --exclude-schema=cron > $OUT/db.sql || exit 1
  for i in {1..$JOBS}; do start_worker $i || { echo "could not start test worker $i"; exit 1 }; done
  rm -f $OUT/db.sql
fi
for i in {1..$JOBS}; do (( JOBS )) && worker $i & done
(( ${TESTS[(Ie)e2e12]} )) && voice &
wait
q $T/cleanup.sql
# the preview shares this database: put its test logins and running sample sessions back
q $T/setup.sql; q $R/seed.sql
echo "output in $OUT"
[[ ! -e $OUT/failed ]]
