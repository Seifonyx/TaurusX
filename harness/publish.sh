#!/bin/sh
# A new version.txt on taurus-060 becomes a pre-release, a test build: the in-app update skips pre-releases unless its
# Test builds switch is on (the developer's phone), so nobody else gets a build before it is confirmed on a device.
# Once it is, it is made a release, the same files, for everyone:
#     gh release edit v<version> -R Seifonyx/TaurusX --prerelease=false --latest
# After harness/package.sh,
# from the repository's root, with GH_TOKEN and GITHUB_REPOSITORY set:
#     sh harness/publish.sh <commit>
# Used by the workflow's ci job and by the keeper (harness/keeper.sh).
set -eu
SHA=$1
v=$(tr -d '\r\n ' < version.txt)
if gh release view "v$v" -R "$GITHUB_REPOSITORY" >/dev/null 2>&1; then echo "v$v is already released"; exit 0; fi
cp tweak/.theos/obj/spotifyglass.dylib taurus-fixes/.theos/obj/TaurusFixes.dylib .
# The notes people read, in the update screen and on GitHub: whats-new.md's section for this version, written for them;
# without one, a line that says as much as an app store's would. A pre-release is marked as one by GitHub and the app.
notes=$(awk -v v="## $v" '$0 == v {on = 1; next} on && /^## / {exit} on {print}' whats-new.md 2>/dev/null | sed '/./,$!d')
[ -n "$notes" ] || notes=$(printf '### Improved\n- Performance and stability improvements.')
# Two runs of one version can publish at once (a push never cancels a run that is publishing); the one that finds the
# release made by the other in the meantime is done, not failed.
if ! gh release create "v$v" spotifyglass.dylib TaurusX.dylib spotifyglass-placeholder.dylib TaurusFixes.dylib -R "$GITHUB_REPOSITORY" \
    --prerelease --target "$SHA" --title "TaurusX $v" \
    --notes "$notes"; then
    gh release view "v$v" -R "$GITHUB_REPOSITORY" >/dev/null 2>&1 || exit 1
    echo "v$v was published by another run meanwhile"
fi
echo "published v$v (a test build, pre-release)"
