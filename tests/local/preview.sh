#!/bin/zsh
# See the working copy in a browser against the LOCAL database (live data is never touched).
#   tests/local/preview.sh        then open http://localhost:8765   (Ctrl-C stops it)
R=${0:A:h}; ROOT=${R:h:h}; PORT=${1:-8765}
C=$(docker ps --format '{{.Names}}' | grep supabase_db | head -1)
[[ -n $C ]] || { echo "local stack is not running: supabase start"; exit 1 }
# let the local database accept this page, and give it people to log in with (passcode uitest-pass)
docker exec -i $C psql -U postgres -q -v ON_ERROR_STOP=1 >/dev/null <<SQL
update public.app_config set value = value || '["http://localhost:$PORT"]'::jsonb where key = 'allowed_origins' and not value ? 'http://localhost:$PORT';
SQL
[[ $(docker exec -i $C psql -U postgres -qtAc "select count(*) from public.users where username like 'zz\_ui\_%'") -gt 0 ]] || docker exec -i $C psql -U postgres -q < $ROOT/tests/e2e/setup.sql
docker exec -i $C psql -U postgres -q -v ON_ERROR_STOP=1 >/dev/null < $R/seed.sql || exit 1
SITE=$(mktemp -d); cp -R $ROOT/index.html $ROOT/admin.html $ROOT/assets $SITE/
eval "$(cd $ROOT && supabase status -o env 2>/dev/null | grep -E '^(API_URL|PUBLISHABLE_KEY)=')"
sed -i '' "s#^const SUPABASE_URL = .*#const SUPABASE_URL = '$API_URL';#; s#^const SUPABASE_KEY = .*#const SUPABASE_KEY = '$PUBLISHABLE_KEY';#" $SITE/assets/app.js
grep -q "$API_URL" $SITE/assets/app.js || { echo "could not point the page at the local database"; exit 1 }
echo "preview (local data only): http://localhost:$PORT   log in as zz_ui_root / uitest-pass"
cd $SITE && exec python3 -m http.server $PORT --bind 127.0.0.1
