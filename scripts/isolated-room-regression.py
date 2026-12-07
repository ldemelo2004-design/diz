"""Apply the room migration in disposable Postgres and execute its actual cleanup SQL.
The fixture does not emulate the pg_cron scheduler; hosted scheduling is a separate gate.
"""
from pathlib import Path
import os
import re
import subprocess

if os.environ.get("PGDATABASE") != "diz_fixture" or os.environ.get("PGHOST") != "127.0.0.1":
    raise SystemExit("Refusing to run outside the disposable local fixture")

def psql(sql):
    subprocess.run(["psql", "-v", "ON_ERROR_STOP=1"], input=sql, text=True, check=True)

migration = Path("database/geo_rooms_replace_feed.sql").read_text()
extension = "create extension if not exists pg_cron with schema pg_catalog;"
pattern = r"select cron\.schedule\('diz-geo-room-expiry','\*/5 \* \* \* \*',\$job\$(.*?)\$job\$\);"
matches = list(re.finditer(pattern, migration, re.S))
if migration.count(extension) != 1 or len(matches) != 1:
    raise SystemExit("Room scheduler changed: review the isolated scheduler contract")
job = matches[0].group(1)
ddl = migration.replace(extension, "").replace(matches[0].group(0), "")
psql(ddl)
psql(Path("tests/sql-fixture/rooms.sql").read_text())
psql(job)
psql(Path("tests/sql-fixture/rooms_expiry.sql").read_text())
print("PASS: actual room migration, authorization, send/edit/delete/report/block/retention and retired feed; pg_cron scheduling not emulated")
