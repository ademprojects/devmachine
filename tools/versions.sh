# shellcheck shell=bash
# Sourced by the download scripts. Reads tool versions from the single
# source of truth inventory/group_vars/all/versions.json (also loaded by
# Ansible as group_vars, see devmachine_versions in the role defaults).
#
#   version_of <dotted.key>   e.g. version_of go           -> 1.26.3
#                                  version_of node.versions -> v24.15.0 v22.22.3

VERSIONS_FILE="${VERSIONS_FILE:-$REPO_ROOT/inventory/group_vars/all/versions.json}"

version_of() {
  python3 -I -c '
import json, sys
value = json.load(open(sys.argv[1]))["devmachine_versions"]
for key in sys.argv[2].split("."):
    value = value[key]
print(" ".join(value) if isinstance(value, list) else value)
' "$VERSIONS_FILE" "$1" 2>/dev/null || {
    echo "ERROR: cannot read devmachine_versions.$1 from $VERSIONS_FILE" >&2
    return 1
  }
}
