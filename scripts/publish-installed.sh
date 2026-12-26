#!/bin/bash
# Publish a verified installation. Run again after an interrupted upload.
set -euo pipefail
cd "$(dirname "$0")/.."
repo=zrf2ny9fhy-hash/firestone
branch=master
fail() { echo "$*" >&2; exit 1; }
[[ "$(git remote get-url origin)" == "https://github.com/$repo.git" &&
   "$(git remote get-url --push origin)" == "https://github.com/$repo.git" &&
   "$(git branch --show-current)" == "$branch" ]] || fail "Unexpected Firestone repository or branch"
[[ -z "$(git status --porcelain)" ]] || fail "Review and commit release changes first"
head=$(git rev-parse HEAD)
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
build=$(plutil -extract CFBundleVersion raw Info.plist)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build" =~ ^[0-9]+$ ]] || fail "Invalid version"
tag="v$version"
file="Firestone-$version-macOS-arm64.zip"
app=dist/Firestone.app
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
git fetch --quiet origin "refs/heads/$branch:refs/remotes/origin/$branch"
git merge-base --is-ancestor "origin/$branch" "$head" || fail "Remote branch has diverged"
git log --format= --name-only "origin/$branch..$head" > "$temp/changes"
private='(^|/)(screenshots?|diagnostics?|\.env(\..*)?|[^/]*\.(log|sqlite3?|db|har|p12|pfx|pem|key|mobileprovision|zip|dmg))(/|$)'
if grep -Eiq "$private" "$temp/changes"; then fail "Private or packaged files in outgoing commits"; fi
git ls-remote origin "refs/tags/$tag" > "$temp/tag"
if [[ -s "$temp/tag" && "$(cut -f1 "$temp/tag")" != "$head" ]]; then
    fail "The release tag already points to a different commit"
fi
if [[ "${1:-}" == "--preflight" ]]; then
    gh repo view "$repo" --json viewerPermission --jq .viewerPermission | grep -Eq '^(ADMIN|MAINTAIN|WRITE)$' || fail "GitHub write access required"
    exit 0
fi

scripts/verify-installed.sh
codesign -dv "$app" 2>&1 | grep 'Signature size' >/dev/null || fail "Development or distribution signature required"
diff -qr "$app" /Applications/Firestone.app
find "$app" -type f > "$temp/files"
if grep -Eiq "$private|/meta_decks_live\.json$" "$temp/files"; then fail "Unexpected files in release bundle"; fi
if [[ ! -f "dist/$file" ]]; then
    ditto -c -k --keepParent "$app" "$temp/$file"
    mv "$temp/$file" "dist/$file"
fi
ditto -xk "dist/$file" "$temp/unpacked"
diff -qr "$app" "$temp/unpacked/Firestone.app"
codesign --verify --deep --strict "$temp/unpacked/Firestone.app"
(cd dist && shasum -a 256 "$file") > "$temp/$file.sha256"
if [[ -f "dist/$file.sha256" ]]; then
    cmp "$temp/$file.sha256" "dist/$file.sha256"
else
    cp "$temp/$file.sha256" "dist/"
fi
out=$(git config --local --get firestone.releaseDirectory || true)
if [[ -n "$out" ]]; then
    for asset in "$file" "$file.sha256"; do
        if [[ -e "$out/$asset" ]]; then cmp "dist/$asset" "$out/$asset"; else cp "dist/$asset" "$out/"; fi
    done
fi
[[ "$(git rev-parse HEAD)" == "$head" && -z "$(git status --porcelain)" ]] || fail "Release changed during validation"
git push origin "$head:refs/heads/$branch"
if ! gh release view "$tag" --repo "$repo" --json isDraft > "$temp/release"; then
    notes="Firestone $version · macOS arm64 · Build $build"
    if [[ -f "docs/releases/$tag.md" ]]; then
        gh release create "$tag" --repo "$repo" --target "$head" --draft --title "$notes" --notes-file "docs/releases/$tag.md"
    else
        gh release create "$tag" --repo "$repo" --target "$head" --draft --title "$notes" --generate-notes
    fi
fi
gh release view "$tag" --repo "$repo" --json isDraft,targetCommitish,assets > "$temp/release"
if [[ "$(plutil -extract isDraft raw "$temp/release")" == true ]]; then
    [[ "$(plutil -extract targetCommitish raw "$temp/release")" == "$head" ]] || fail "Different draft target"
    gh release view "$tag" --repo "$repo" --json assets --jq '.assets[].name' > "$temp/assets"
    for asset in "$file" "$file.sha256"; do
        if ! grep -Fxq "$asset" "$temp/assets"; then
            gh release upload "$tag" "dist/$asset" --repo "$repo"
        fi
    done
    gh release view "$tag" --repo "$repo" --json assets --jq '.assets[] | [.name,.digest] | join(" ")' > "$temp/digests"
    for asset in "$file" "$file.sha256"; do
        hash=$(shasum -a 256 "dist/$asset" | cut -d' ' -f1)
        grep -Fxq "$asset sha256:$hash" "$temp/digests" || fail "Draft asset mismatch"
    done
    gh release edit "$tag" --repo "$repo" --draft=false --latest
fi
git ls-remote origin "refs/heads/$branch" "refs/tags/$tag" > "$temp/remote"
[[ "$(grep -c "^$head" "$temp/remote")" == 2 ]] || fail "Remote commit or tag mismatch"
[[ "$(gh api "repos/$repo/releases/latest" --jq .tag_name)" == "$tag" ]] || fail "Latest release mismatch"
gh release download "$tag" --repo "$repo" -D "$temp/download" -p "$file" -p "$file.sha256"
(cd "$temp/download" && shasum -a 256 -c "$file.sha256")
cmp "dist/$file" "$temp/download/$file"
cmp "dist/$file.sha256" "$temp/download/$file.sha256"
echo "Verified $tag ($head)"
echo "https://github.com/$repo/releases/download/$tag/$file"
