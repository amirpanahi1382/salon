#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../apps/mobile"
: "${API_BASE_URL:?Set the public HTTPS API URL}"
: "${SALON_SIGNING_PROPERTIES:?Set the absolute path of the private signing properties file}"
export SALON_SIGNING_PROPERTIES
# Fail before Gradle work, without printing configuration values.
python3 - <<'PY'
import os,sys,urllib.parse
from pathlib import Path
u=urllib.parse.urlsplit(os.environ['API_BASE_URL'])
if u.scheme!='https' or not u.hostname or u.hostname in ['localhost','127.0.0.1','10.0.2.2','::1'] or u.username or u.password or u.query or u.fragment:
 sys.exit('Release requires an HTTPS API hostname without credentials, query or fragment')
if not Path(os.environ['SALON_SIGNING_PROPERTIES']).is_file():sys.exit('Private signing properties not found')
PY
flutter build apk --release --dart-define="API_BASE_URL=$API_BASE_URL" "$@"
