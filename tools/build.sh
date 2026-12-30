#!/bin/sh
# Build every driver into c4z/<version>/ (version = DRIVER_VERSION of the bridge).
# Usage, from the repo root: sh tools/build.sh
set -e
V=$(sed -n "s/^DRIVER_VERSION = '\(.*\)'/\1/p" src/bridge/driver.lua)
mkdir -p "c4z/$V"
for p in bridge:my_leviton_bridge breaker:leviton_smart_breaker outlet:leviton_smart_outlet dimmer:leviton_smart_dimmer fan:leviton_smart_fan; do
  d=${p%%:*}; n=${p##*:}
  rm -f "c4z/$V/$n.c4z"
  (cd "src/$d" && zip -q -r -X "../../c4z/$V/$n.c4z" driver.xml driver.lua hub_reporter.lua theory_updater.lua www -x '*.DS_Store')
  echo "c4z/$V/$n.c4z"
done
