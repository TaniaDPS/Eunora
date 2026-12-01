
#!/bin/sh
set -eu

if [ "${P21_CONFIRM_NONPROD:-}" != "YES" ]; then
    echo "BLOCKED: explicitly confirm a non-production database"
    exit 2
fi

if [ -z "${POSTGRES_DB:-}" ] || [ -z "${POSTGRES_USER:-}" ]; then
    echo "BLOCKED: PostgreSQL environment variables are missing"
    exit 2
fi

case "$POSTGRES_DB" in
    postgres|template0|template1|*_prod|*_production)
        echo "BLOCKED: unsafe source database name"
        exit 2
        ;;
esac

suffix="$(date +%s)_$$"
target="p21_restore_${suffix}"
backup="/tmp/${target}.dump"
created=0

cleanup() {
    if [ "$created" -eq 1 ]; then
        dropdb --if-exists -U "$POSTGRES_USER" "$target" || true
    fi
    rm -f "$backup"
}
trap cleanup EXIT

pg_dump -Fc -U "$POSTGRES_USER" -d "$POSTGRES_DB" -f "$backup"
pg_restore --list "$backup" > /dev/null

createdb -T template0 -U "$POSTGRES_USER" "$target"
created=1

pg_restore --exit-on-error --no-owner --no-acl \
    -U "$POSTGRES_USER" -d "$target" "$backup"

for sql in 'SELECT version_num FROM alembic_version' \
           'SELECT COUNT(*) FROM anonymous_profiles' \
           'SELECT COUNT(*) FROM anonymous_sessions'; do
    source_result="$(psql -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "$sql")"
    restored_result="$(psql -At -U "$POSTGRES_USER" -d "$target" -c "$sql")"

    if [ "$source_result" != "$restored_result" ]; then
        echo "FAILED: restored schema or counts do not match"
        exit 1
    fi
done

echo "PASS: backup restored into an isolated temporary database"
