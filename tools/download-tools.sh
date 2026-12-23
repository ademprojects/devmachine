#!/usr/bin/env bash
# Download standalone developer tool tarballs / AppImages / RPMs that are not
# mirrored in Nexus and drop them into the matching role's files/ directory.
#
# Versions come from inventory/group_vars/all/versions.json (single source of
# truth, also read by the role defaults). Env vars below still override for a
# one-off run, but the roles then fail their "bundled version" asserts unless
# versions.json is changed too.
#
# Usage:
#   bash tools/download-tools.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=tools/versions.sh
. "$SCRIPT_DIR/versions.sh"

POSTMAN_DIR="$REPO_ROOT/roles/app_postman/files"
NEXTCLOUD_DIR="$REPO_ROOT/roles/app_nextcloud/files"
KEEPASSXC_DIR="$REPO_ROOT/roles/app_keepassxc/files"
PYENV_DIR="$REPO_ROOT/roles/app_pyenv/files"
NVM_DIR="$REPO_ROOT/roles/app_nvm/files"
GO_DIR="$REPO_ROOT/roles/app_go/files"
MAVEN_DIR="$REPO_ROOT/roles/app_maven/files"
VSCODE_DIR="$REPO_ROOT/roles/app_vscode/files"
OPENVOX_DIR="$REPO_ROOT/roles/app_openvox_agent/files"
mkdir -p "$POSTMAN_DIR" "$NEXTCLOUD_DIR" "$KEEPASSXC_DIR" "$PYENV_DIR" "$NVM_DIR" "$GO_DIR" "$MAVEN_DIR" "$VSCODE_DIR" "$OPENVOX_DIR"

curl_opts=( --fail --location --retry 3 --connect-timeout 15 --show-error )

assert_nonempty() {
  # Usage: assert_nonempty <path> <context>
  local f="$1" ctx="$2"
  [[ -s "$f" ]] || { echo "ERROR: empty/missing download: $f ($ctx)" >&2; exit 1; }
}

# Returns the most recently modified non-.gitkeep file in $1. Used to find
# the file curl just wrote via --remote-header-name --remote-name (older
# curls report the wrong filename via --write-out %{filename_effective}).
newest_in() {
  find "$1" -maxdepth 1 -type f ! -name '.gitkeep' -printf '%T@ %p\n' \
    | sort -rn | head -1 | cut -d' ' -f2-
}

# Wipes everything in $1 except .gitkeep. Each role's files/ dir is
# dedicated, so this is safe and lets us avoid the curl --remote-header-name
# "won't overwrite" failure when upstream filenames change between runs
# (e.g. Postman renamed Postman-linux-x64-<ver>.tar.gz to
# postman-linux-x64.tar.gz without a version segment).
cleanup_dir() {
  find "$1" -maxdepth 1 -type f ! -name '.gitkeep' -delete 2>/dev/null || true
}

github_latest_tag() {
  # Resolves the latest release tag for a GitHub repo. Set GH_TOKEN in the env
  # to authenticate the call (unauth limit: 60 requests/hour per IP).
  local repo="$1"
  local api_url="https://api.github.com/repos/${repo}/releases/latest"
  local auth=()
  [[ -n "${GH_TOKEN:-}" ]] && auth=( -H "Authorization: Bearer ${GH_TOKEN}" )
  local tag
  tag=$(curl "${curl_opts[@]}" -s "${auth[@]}" "$api_url" \
    | grep -oE '"tag_name":\s*"[^"]+"' \
    | head -1 \
    | sed -E 's/.*"([^"]+)"$/\1/')
  if [[ -z "$tag" ]]; then
    echo "ERROR: could not resolve latest tag for ${repo} via ${api_url}" >&2
    echo "       (GitHub API may be rate-limited — export GH_TOKEN with a personal access token)" >&2
    return 1
  fi
  printf '%s' "$tag"
}

# ---- Postman ----------------------------------------------------------------

echo ">>> Cleaning previous Postman files in $POSTMAN_DIR"
cleanup_dir "$POSTMAN_DIR"

echo ">>> Downloading latest Postman Linux x64 tarball"
(cd "$POSTMAN_DIR" && curl "${curl_opts[@]}" \
  --remote-header-name --remote-name \
  https://dl.pstmn.io/download/latest/linux_64)
postman_saved=$(newest_in "$POSTMAN_DIR")
assert_nonempty "$postman_saved" "Postman"

# ---- Nextcloud desktop client ----------------------------------------------
# Binaries live in nextcloud-releases/desktop, not the source repo
# nextcloud/desktop (the source repo's releases have no attached assets).

echo ">>> Cleaning previous Nextcloud files in $NEXTCLOUD_DIR"
cleanup_dir "$NEXTCLOUD_DIR"

NC_VER="${NEXTCLOUD_VERSION:-$(version_of nextcloud)}"
if [[ "$NC_VER" == latest ]]; then
  NC_TAG="$(github_latest_tag nextcloud-releases/desktop)" || exit 1
else
  NC_TAG="v${NC_VER}"
fi
NC_VER="${NC_TAG#v}"
NC_FILE="Nextcloud-${NC_VER}-x86_64.AppImage"
echo ">>> Downloading Nextcloud ${NC_VER}"
curl "${curl_opts[@]}" \
  --output "$NEXTCLOUD_DIR/$NC_FILE" \
  "https://github.com/nextcloud-releases/desktop/releases/download/${NC_TAG}/${NC_FILE}"
assert_nonempty "$NEXTCLOUD_DIR/$NC_FILE" "Nextcloud $NC_VER"

# ---- KeePassXC --------------------------------------------------------------

echo ">>> Cleaning previous KeePassXC files in $KEEPASSXC_DIR"
cleanup_dir "$KEEPASSXC_DIR"

# KeePassXC tags carry no "v" prefix.
KPXC_VER="${KEEPASSXC_VERSION:-$(version_of keepassxc)}"
if [[ "$KPXC_VER" == latest ]]; then
  KPXC_TAG="$(github_latest_tag keepassxreboot/keepassxc)" || exit 1
else
  KPXC_TAG="${KPXC_VER}"
fi
KPXC_VER="${KPXC_TAG#v}"
KPXC_FILE="KeePassXC-${KPXC_VER}-x86_64.AppImage"
echo ">>> Downloading KeePassXC ${KPXC_VER}"
curl "${curl_opts[@]}" \
  --output "$KEEPASSXC_DIR/$KPXC_FILE" \
  "https://github.com/keepassxreboot/keepassxc/releases/download/${KPXC_TAG}/${KPXC_FILE}"
assert_nonempty "$KEEPASSXC_DIR/$KPXC_FILE" "KeePassXC $KPXC_VER"

# ---- pyenv + CPython source -----------------------------------------------
# pyenv itself is a shell tool, not a PyPI package — no Nexus pip mirror can
# help. Pull the tagged tarball from GitHub; the role discovers whichever
# pyenv-*.tar.gz landed here and unpacks it on the target.
#
# pyenv install <X.Y.Z> normally downloads the CPython source from
# PYTHON_BUILD_MIRROR_URL (defaults to a Nexus raw repo that may not exist).
# We instead pre-fetch Python-<ver>.tar.xz from python.org here and the role
# drops it into $PYENV_ROOT/cache/ — python-build then uses the cache and
# never tries to reach the mirror. Bundled releases: python.versions in
# versions.json.

echo ">>> Cleaning previous pyenv files in $PYENV_DIR"
cleanup_dir "$PYENV_DIR"

PYENV_VER="${PYENV_VERSION:-$(version_of pyenv)}"
if [[ "$PYENV_VER" == latest ]]; then
  PYENV_TAG="$(github_latest_tag pyenv/pyenv)" || exit 1
else
  PYENV_TAG="v${PYENV_VER}"
fi
PYENV_VER="${PYENV_TAG#v}"
PYENV_FILE="pyenv-${PYENV_VER}.tar.gz"
echo ">>> Downloading pyenv ${PYENV_VER}"
curl "${curl_opts[@]}" \
  --output "$PYENV_DIR/$PYENV_FILE" \
  "https://github.com/pyenv/pyenv/archive/refs/tags/${PYENV_TAG}.tar.gz"
assert_nonempty "$PYENV_DIR/$PYENV_FILE" "pyenv $PYENV_VER"

# Bundle every CPython line the devmachine ships (python.versions).
_versions="${PYTHON_VERSIONS:-$(version_of python.versions)}"
read -ra PYTHON_VERSIONS <<< "$_versions"
for pyver in "${PYTHON_VERSIONS[@]}"; do
  py_file="Python-${pyver}.tar.xz"
  echo ">>> Downloading CPython ${pyver} source tarball"
  curl "${curl_opts[@]}" \
    --output "$PYENV_DIR/$py_file" \
    "https://www.python.org/ftp/python/${pyver}/${py_file}"
  assert_nonempty "$PYENV_DIR/$py_file" "Python ${pyver}"
done

# ---- nvm + Node binaries --------------------------------------------------
# nvm is a shell tool — not on the npm registry, not on PyPI. The role uses
# Auto-Discovery and serves the Node binaries via a local file:// mirror,
# so neither the Nexus raw repo for nvm nor the Nexus nodejs-dist mirror is
# required at provisioning time. Versions: nvm / node.versions in versions.json.

echo ">>> Cleaning previous nvm files in $NVM_DIR"
cleanup_dir "$NVM_DIR"

NVM_VER="${NVM_VERSION:-$(version_of nvm)}"
if [[ "$NVM_VER" == latest ]]; then
  NVM_TAG="$(github_latest_tag nvm-sh/nvm)" || exit 1
else
  NVM_TAG="v${NVM_VER}"
fi
NVM_VER="${NVM_TAG#v}"
NVM_FILE="nvm-${NVM_VER}.tar.gz"
echo ">>> Downloading nvm ${NVM_VER}"
curl "${curl_opts[@]}" \
  --output "$NVM_DIR/$NVM_FILE" \
  "https://github.com/nvm-sh/nvm/archive/refs/tags/${NVM_TAG}.tar.gz"
assert_nonempty "$NVM_DIR/$NVM_FILE" "nvm $NVM_VER"

# Bundle every LTS line the devmachine ships (node.versions).
# SHASUMS256.txt is not fetched — the role generates a one-line checksum file
# from the bundled tarball at provisioning time. Keeps the bundle smaller and
# avoids depending on nodejs.org being reachable for the SHASUMS file.
_versions="${NODE_VERSIONS:-$(version_of node.versions)}"
read -ra NODE_VERSIONS <<< "$_versions"
for ver in "${NODE_VERSIONS[@]}"; do
  node_file="node-${ver}-linux-x64.tar.xz"
  echo ">>> Downloading Node ${ver} binary"
  curl "${curl_opts[@]}" \
    --output "$NVM_DIR/$node_file" \
    "https://nodejs.org/dist/${ver}/node-${ver}-linux-x64.tar.xz"
  assert_nonempty "$NVM_DIR/$node_file" "Node ${ver} binary"
done

# ---- Go toolchain ---------------------------------------------------------
# Pre-built Linux/amd64 tarball from go.dev (go in versions.json). The role
# auto-discovers the bundled tarball and derives the version from its name.

echo ">>> Cleaning previous Go files in $GO_DIR"
cleanup_dir "$GO_DIR"

GO_VERSION="${GO_VERSION:-$(version_of go)}"
GO_FILE="go${GO_VERSION}.linux-amd64.tar.gz"
echo ">>> Downloading Go ${GO_VERSION}"
curl "${curl_opts[@]}" \
  --output "$GO_DIR/$GO_FILE" \
  "https://go.dev/dl/${GO_FILE}"
assert_nonempty "$GO_DIR/$GO_FILE" "Go ${GO_VERSION}"

# ---- Maven ---------------------------------------------------------------
# Multi-version bundle from Apache archive (works for both current and older
# releases). Versions: maven.versions in versions.json.

echo ">>> Cleaning previous Maven files in $MAVEN_DIR"
cleanup_dir "$MAVEN_DIR"

_versions="${MAVEN_VERSIONS:-$(version_of maven.versions)}"
read -ra MAVEN_VERSIONS <<< "$_versions"
for ver in "${MAVEN_VERSIONS[@]}"; do
  mvn_file="apache-maven-${ver}-bin.tar.gz"
  echo ">>> Downloading Maven ${ver}"
  curl "${curl_opts[@]}" \
    --output "$MAVEN_DIR/$mvn_file" \
    "https://archive.apache.org/dist/maven/maven-3/${ver}/binaries/${mvn_file}"
  assert_nonempty "$MAVEN_DIR/$mvn_file" "Maven ${ver}"
done

# ---- VS Code Linux RPM ----------------------------------------------------
# vscode in versions.json: a specific build (e.g. 1.107.1) or "latest" stable
# from update.code.visualstudio.com.

echo ">>> Cleaning previous VS Code files in $VSCODE_DIR"
cleanup_dir "$VSCODE_DIR"

VSCODE_VERSION="${VSCODE_VERSION:-$(version_of vscode)}"

echo ">>> Downloading VS Code ${VSCODE_VERSION} Linux RPM"
(cd "$VSCODE_DIR" && curl "${curl_opts[@]}" --remote-header-name --remote-name \
  "https://update.code.visualstudio.com/${VSCODE_VERSION}/linux-rpm-x64/stable")
vscode_rpm=$(newest_in "$VSCODE_DIR")
assert_nonempty "$vscode_rpm" "VS Code ${VSCODE_VERSION} RPM"

# ---- OpenVox agent RPM ----------------------------------------------------
# openvox_agent in versions.json (also used by app_openvox_agent_version).

OPENVOX_AGENT_VERSION="${OPENVOX_AGENT_VERSION:-$(version_of openvox_agent)}"
OPENVOX_MAJOR="${OPENVOX_AGENT_VERSION%%.*}"
openvox_rpm="openvox-agent-${OPENVOX_AGENT_VERSION}.el9.x86_64.rpm"

echo ">>> Cleaning previous OpenVox agent files in $OPENVOX_DIR"
cleanup_dir "$OPENVOX_DIR"

echo ">>> Downloading OpenVox agent ${OPENVOX_AGENT_VERSION} (el9)"
curl "${curl_opts[@]}" -o "$OPENVOX_DIR/$openvox_rpm" \
  "https://yum.voxpupuli.org/openvox${OPENVOX_MAJOR}/el/9/x86_64/${openvox_rpm}"
assert_nonempty "$OPENVOX_DIR/$openvox_rpm" "OpenVox agent ${OPENVOX_AGENT_VERSION} RPM"

# ---- jig (Vox Pupuli, part of the voxbox Puppet tooling) -------------------
# GitHub release of voxpupuli/jig; verified against the release's
# sha256sums.txt. jig in versions.json (also used by app_openvox_agent_extra_rpms).

JIG_VERSION="${JIG_VERSION:-$(version_of jig)}"
jig_rpm="jig_${JIG_VERSION}_linux_amd64.rpm"
jig_base="https://github.com/voxpupuli/jig/releases/download/v${JIG_VERSION}"

echo ">>> Downloading jig ${JIG_VERSION} RPM"
curl "${curl_opts[@]}" -o "$OPENVOX_DIR/$jig_rpm" "${jig_base}/${jig_rpm}"
assert_nonempty "$OPENVOX_DIR/$jig_rpm" "jig ${JIG_VERSION} RPM"

jig_sums="$(mktemp)"
curl "${curl_opts[@]}" -s -o "$jig_sums" "${jig_base}/sha256sums.txt"
(cd "$OPENVOX_DIR" && grep " ${jig_rpm}\$" "$jig_sums" | sha256sum -c -) \
  || { rm -f "$jig_sums"; echo "ERROR: jig checksum verification failed" >&2; exit 1; }
rm -f "$jig_sums"

echo ""
echo "Done."
echo ""
echo "Postman files:"
ls -lh "$POSTMAN_DIR" | grep -Ev '^total|\.gitkeep' || true
echo ""
echo "Nextcloud files:"
ls -lh "$NEXTCLOUD_DIR" | grep -Ev '^total|\.gitkeep' || true
echo ""
echo "KeePassXC files:"
ls -lh "$KEEPASSXC_DIR" | grep -Ev '^total|\.gitkeep' || true
echo ""
echo "pyenv files:"
ls -lh "$PYENV_DIR" | grep -Ev '^total|\.gitkeep' || true
echo ""
echo "nvm files:"
ls -lh "$NVM_DIR" | grep -Ev '^total|\.gitkeep' || true
echo ""
echo "Go files:"
ls -lh "$GO_DIR" | grep -Ev '^total|\.gitkeep' || true
echo ""
echo "Maven files:"
ls -lh "$MAVEN_DIR" | grep -Ev '^total|\.gitkeep' || true
echo ""
echo "VS Code files:"
ls -lh "$VSCODE_DIR" | grep -Ev '^total|\.gitkeep' || true
echo ""
echo "OpenVox agent files:"
ls -lh "$OPENVOX_DIR" | grep -Ev '^total|\.gitkeep' || true
echo ""
echo "SHA256 (paste into host_vars / role defaults if pinning):"
find "$POSTMAN_DIR" "$NEXTCLOUD_DIR" "$KEEPASSXC_DIR" "$PYENV_DIR" "$NVM_DIR" "$GO_DIR" "$MAVEN_DIR" "$VSCODE_DIR" "$OPENVOX_DIR" -type f ! -name '.gitkeep' -print0 \
  | sort -z | xargs -0 -r sha256sum
