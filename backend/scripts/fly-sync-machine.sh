#!/usr/bin/env bash
# (Re)creates the Fly Machine that runs `spiccioli sync-due` every hour, on the given image.
# Usage, from backend/: scripts/fly-sync-machine.sh registry.fly.io/<app>:<label>
# The deploy workflow runs it after `fly deploy`, so the sync uses the image just released.
# The Machine is replaced rather than updated, so its whole definition lives here.
set -euo pipefail

image="${1:?usage: $0 IMAGE}"
role="sync-due"

machines_with_role() {
  flyctl machines list --json | jq -r --arg role "$role" '.[] | select(.config.metadata.role == $role) | .id'
}

old=$(machines_with_role)

# --restart no: a crash exits 1 and is not retried blindly; the next hour tries again.
# App secrets reach every Machine of the app; fly.toml [env] does not, hence BANK_PROVIDER here.
flyctl machine run "$image" spiccioli sync-due \
  --schedule hourly \
  --restart no \
  --region arn \
  --vm-size shared-cpu-1x \
  --vm-memory 512 \
  --env BANK_PROVIDER=enable_banking \
  --metadata role="$role" \
  --detach

# The new Machine exists: only now remove the previous ones, so the sync is never left without one.
for id in $old; do
  flyctl machine destroy "$id" --force
done
