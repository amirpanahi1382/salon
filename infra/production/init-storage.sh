#!/bin/sh
set -eu
# Avoid echoing provider/storage credentials, including mc failure diagnostics.
i=0
until mc alias set local http://minio:9000 "$(cat /run/secrets/minio_root_user)" "$(cat /run/secrets/minio_root_password)" >/dev/null 2>&1; do
  i=$((i+1)); [ "$i" -lt 30 ] || exit 1; sleep 2
done
mc mb --ignore-existing "local/$MINIO_BUCKET" >/dev/null 2>&1
mc anonymous set none "local/$MINIO_BUCKET" >/dev/null 2>&1
mc admin user add local "$(cat /run/secrets/minio_app_user)" "$(cat /run/secrets/minio_app_password)" >/dev/null 2>&1
cat >/tmp/policy.json <<POLICY
{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["s3:GetObject","s3:PutObject","s3:DeleteObject"],"Resource":["arn:aws:s3:::$MINIO_BUCKET/*"]}]}
POLICY
mc admin policy create local app-private-bucket /tmp/policy.json >/dev/null 2>&1
mc admin policy attach local app-private-bucket --user "$(cat /run/secrets/minio_app_user)" >/dev/null 2>&1
printf 'Private storage configured\n'
