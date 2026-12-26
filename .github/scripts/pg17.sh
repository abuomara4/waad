#!/usr/bin/env bash
# A throwaway PostgreSQL 17 on localhost:5432 for a job. Usage: pg17.sh PASSWORD
# It replaces «services: image: …»: a service is pulled before any step, from one place, and the registry refused GitHub's machines
# («toomanyrequests», twice on 2026-12-26), which stopped a release whose tests had all passed. Here the official image is tried from
# three registries, twice each.
set -euo pipefail
pw="${1:?password}"; img=""
for round in 1 2; do
  for r in mirror.gcr.io/library public.ecr.aws/docker/library docker.io/library; do
    if docker pull -q "$r/postgres:17" >/dev/null 2>&1; then img="$r/postgres:17"; break 2; fi
    echo "not from ${r%%/*} (round $round)"
  done
  sleep 20
done
[ -n "$img" ] || { echo "::error::postgres:17 could not be pulled from any registry: run the job again"; exit 1; }
docker run -d --name waad-pg -e POSTGRES_PASSWORD="$pw" -p 5432:5432 "$img" >/dev/null
for i in $(seq 60); do   # ready on TCP: during its first start the image runs a server that answers on the socket only
  if docker exec waad-pg pg_isready -q -h 127.0.0.1; then echo "postgres 17 ready (${img%%/*})"; exit 0; fi; sleep 1; done
echo "::error::postgres did not start"; docker logs waad-pg 2>&1 | tail -5; exit 1
