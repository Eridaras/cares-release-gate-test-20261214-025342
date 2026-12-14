#!/bin/sh
# Copyright (C) The c-ares project and its contributors
# SPDX-License-Identifier: MIT

# Run from a trusted policy checkout with the authorized OpenPGP keys.
set -eu

if [ "$#" -ne 4 ]; then
  printf '%s\n' 'Usage: verify-release-tag.sh REPOSITORY TAG_REF COMMIT RELEASE_KEYS.asc' >&2
  exit 2
fi

repo=$1
ref=$2
expected_commit=$3
trusted_keys=$4

reject() {
  printf '%s\n' "$1" >&2
  exit 1
}

case "$ref" in
  refs/tags/v*) ;;
  *) reject 'Expected a release tag ref under refs/tags/v*.' ;;
esac

tag_object=$(git -C "$repo" rev-parse --verify --end-of-options "$ref^{tag}" 2>/dev/null) ||
  reject 'The ref does not identify an annotated tag.'
target=$(git -C "$repo" rev-parse --verify --end-of-options "$tag_object^{commit}" 2>/dev/null) ||
  reject 'The tag does not identify a commit.'
[ "$target" = "$expected_commit" ] ||
  reject 'The tag does not identify the commit being packaged.'
tag_name=$(git -C "$repo" cat-file tag "$tag_object" | sed -n '3s/^tag //p')
[ "$tag_name" = "${ref#refs/tags/}" ] ||
  reject 'The signed tag name does not match the release ref.'

gpg_program=$(command -v gpg)
GNUPGHOME=$(mktemp -d /tmp/cares-verify.XXXXXX)
export GNUPGHOME
trap 'rm -rf -- "$GNUPGHOME"' EXIT
trap 'exit 1' HUP INT TERM

"$gpg_program" --no-options --batch --import < "$trusted_keys" >/dev/null 2>&1 ||
  reject 'Could not import the authorized release keys.'

if ! git -C "$repo" -c gpg.openpgp.program="$gpg_program" \
  verify-tag --raw "$tag_object" > "$GNUPGHOME/status" 2>&1 ||
  ! grep -q '^\[GNUPG:\] VALIDSIG ' "$GNUPGHOME/status"; then
  reject 'No valid OpenPGP signature from an authorized release key.'
fi

printf '%s\n' "Release tag verified for $target."
