#!/usr/bin/env bash
#
# restic-env.bash  --  SOURCE this, don't execute it.
#
# Exports the RESTIC_* environment (repo URL + REST server creds + repo
# encryption key) by reading them from 1Password at runtime. Both
# restic-backup.bash and restic-verify.bash source this so the credential path
# is defined in exactly one place.
#
# Field mapping verified against the actual 1Password item:
#   repository      -> repo URL (rest:https://<host>:<port>/<repo>), kept out
#                      of this public repo
#   username        -> REST server user (boromir)
#   password        -> REST server (htpasswd) password
#   encryption-pass -> repo encryption key (unrecoverable if lost)
#
# Requires the 1Password CLI 'op' with an unlocked session (desktop-app CLI
# integration, or `op signin`). If op can't read a secret, sourcing this file
# fails (non-zero) and exports nothing, so callers should `source ... || exit 1`.

_restic_env_load() {
  local item="op://Private/BoromirResticBackup"
  local repo user pass key

  command -v op >/dev/null || { echo "ERROR: 1Password CLI 'op' not found." >&2; return 1; }

  repo="$(op read "${item}/repository")" \
    || { echo "ERROR: op read failed (repository) -- unlock 1Password / enable CLI integration." >&2; return 1; }
  user="$(op read "${item}/username")" || { echo "ERROR: op read failed (username)." >&2; return 1; }
  pass="$(op read "${item}/password")" || { echo "ERROR: op read failed (password)." >&2; return 1; }
  key="$(op read "${item}/encryption-pass")" || { echo "ERROR: op read failed (encryption-pass)." >&2; return 1; }

  [[ -n "$repo" && -n "$user" && -n "$pass" && -n "$key" ]] \
    || { echo "ERROR: one or more credentials came back empty from 1Password." >&2; return 1; }

  export RESTIC_REPOSITORY="$repo" RESTIC_REST_USERNAME="$user" \
    RESTIC_REST_PASSWORD="$pass" RESTIC_PASSWORD="$key"
}

# A top-level return ends the source with a failure; exit covers (mis)execution.
if ! _restic_env_load; then
  unset -f _restic_env_load
  return 1 2>/dev/null || exit 1
fi
unset -f _restic_env_load
