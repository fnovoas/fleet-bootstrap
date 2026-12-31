#!/usr/bin/env bash
# Build the fleet-healthcheck .deb package.
#
# Usage: packaging/build-deb.sh VERSION
#
# VERSION is a SemVer string such as 1.2.3 or 1.2.3-rc.1 (a release tag without
# the leading "v"). Outputs:
#   dist/fleet-healthcheck_<version>_all.deb
#   dist/SHA256SUMS
set -euo pipefail

readonly PACKAGE="fleet-healthcheck"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly REPO_ROOT
readonly SEMVER_RE='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?(\+[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?$'

die() {
  printf 'build-deb: %s\n' "$*" >&2
  exit 2
}

[[ $# -eq 1 ]] || die "usage: $0 VERSION"
readonly VERSION=$1
[[ $VERSION =~ $SEMVER_RE ]] || die "not a SemVer version: '$VERSION'"
command -v dpkg-deb >/dev/null || die "dpkg-deb is required"

# Debian sorts '~' before anything else, so a SemVer pre-release (1.0.0-rc.1)
# becomes 1.0.0~rc.1 and sorts before the final 1.0.0, as SemVer requires.
# Only the control file uses it: file names keep the SemVer string, because
# GitHub release assets cannot contain '~'.
DEB_VERSION=${VERSION/-/\~}
readonly DEB_VERSION

readonly BUILD_DIR="$REPO_ROOT/build"
readonly DIST_DIR="$REPO_ROOT/dist"
readonly STAGING="$BUILD_DIR/${PACKAGE}_${VERSION}_all"
readonly DEB_FILE="$DIST_DIR/${PACKAGE}_${VERSION}_all.deb"

# Reproducible timestamps: use the last commit time when building from Git.
if [[ -z ${SOURCE_DATE_EPOCH:-} ]]; then
  SOURCE_DATE_EPOCH=$(git -C "$REPO_ROOT" log -1 --format=%ct 2>/dev/null || date +%s)
fi
export SOURCE_DATE_EPOCH

umask 022
rm -rf "$STAGING"
mkdir -p "$STAGING/DEBIAN" \
  "$STAGING/usr/bin" \
  "$STAGING/etc/fleet-healthcheck" \
  "$STAGING/usr/share/doc/$PACKAGE" \
  "$DIST_DIR"

# Payload
sed "s/@VERSION@/$VERSION/g" "$REPO_ROOT/healthcheck/healthcheck.sh" \
  >"$STAGING/usr/bin/$PACKAGE"
chmod 0755 "$STAGING/usr/bin/$PACKAGE"
install -m 0644 "$REPO_ROOT/healthcheck/healthcheck.conf.example" \
  "$STAGING/etc/fleet-healthcheck/healthcheck.conf"
install -m 0644 "$REPO_ROOT/packaging/debian/copyright" \
  "$STAGING/usr/share/doc/$PACKAGE/copyright"

# Control files
installed_size=$(du -sk --exclude=DEBIAN "$STAGING" | cut -f1)
sed -e "s/@DEB_VERSION@/$DEB_VERSION/" -e "s/@INSTALLED_SIZE@/$installed_size/" \
  "$REPO_ROOT/packaging/debian/control.in" >"$STAGING/DEBIAN/control"
install -m 0644 "$REPO_ROOT/packaging/debian/conffiles" "$STAGING/DEBIAN/conffiles"
chmod 0644 "$STAGING/DEBIAN/control"

# Sanity check: the packaged script reports the version being built.
packaged_version=$(bash "$STAGING/usr/bin/$PACKAGE" -V)
[[ $packaged_version == "$PACKAGE $VERSION" ]] ||
  die "packaged script reports '$packaged_version', expected '$PACKAGE $VERSION'"

rm -f "$DIST_DIR/${PACKAGE}"_*.deb "$DIST_DIR/SHA256SUMS"
dpkg-deb --build --root-owner-group "$STAGING" "$DEB_FILE" >/dev/null

# Bare file names, so the checksums file can be used next to the downloaded .deb.
(cd "$DIST_DIR" && sha256sum -- *.deb >SHA256SUMS)

echo "Built $DEB_FILE"
cat "$DIST_DIR/SHA256SUMS"
