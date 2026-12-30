#!/bin/bash
# The one script to test, build, sign, notarize, install, commit and publish Viadukt.
# tools/release.sh --help explains how to use it. Runs with the bash 3.2 of macOS.
set -euo pipefail
cd "$(dirname "$0")/.."

name=Viadukt
bundle=de.nextproject.viadukt
mac_app=/Applications/$name.app
out=build/release
notary=${NOTARY_PROFILE:-puckwerk-notary} # belongs to the team, not to one app
dry=${DRY_RUN:-0}
[ "$dry" = 1 ] || dry=0

setting() { awk -F'"' -v key="$1:" '$1 ~ "^ *" key { print $2; exit }' project.yml; }
label() { echo "$(setting MARKETING_VERSION)r$(setting CURRENT_PROJECT_VERSION)"; }
fail() { echo "✗ $*" >&2; exit 1; }
step() { echo "→ $*"; }

help() {
    cat << HELP
$name $(label)

  tools/release.sh --build ["What changed"]
      Tests, raises the build number, builds, signs, has the app notarized,
      installs it on this Mac, then commits all changes and pushes them.
  tools/release.sh --release 1.2.0 ["What changed"]
      The same with a new version. Also makes a notarized disk image and
      publishes it as a release on GitHub, with a tag.
  tools/release.sh -V        prints the version
  tools/release.sh --help    this text

Environment:
  DRY_RUN=1            rehearses everything: nothing is notarized, installed, committed, tagged or uploaded
  NOTARY_PROFILE=name  notarytool profile in the keychain, otherwise puckwerk-notary
HELP
}

# MARK: Options

mode= version= message=
has_value() { [ $# -gt 1 ] && [ -n "$2" ] && [ "${2#-}" = "$2" ]; }
[ $# -gt 0 ] || { help; exit; }
while [ $# -gt 0 ]; do
    case $1 in
        -V) echo "$name $(label)"; exit ;;
        -h | --help) help; exit ;;
        --build | --release)
            [ -z "$mode" ] || fail "Choose either --build or --release."
            mode=${1#--}
            if [ "$mode" = release ]; then
                { has_value "$@" && [[ $2 =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; } || fail "--release needs a version like 1.2.0."
                version=$2
                shift
            fi
            if has_value "$@"; then message=$2; shift; fi ;;
        *) fail "Unknown option: $1 (see --help)" ;;
    esac
    shift
done
[ -n "$mode" ] || fail "Choose --build or --release (see --help)."
mkdir -p "$out"

# MARK: Checks before anything changes

for tool in xcodegen jq; do command -v $tool > /dev/null || fail "$tool is missing: brew install $tool"; done
team=$(sed -n 's/^ *DEVELOPMENT_TEAM *= *//p' Config/Signing.xcconfig 2> /dev/null || true)
[ -n "$team" ] || fail "Config/Signing.xcconfig is missing. Copy Config/Signing.xcconfig.example and enter your team ID."

old_version=$(setting MARKETING_VERSION)
old_build=$(setting CURRENT_PROJECT_VERSION)
version=${version:-$old_version}
build=$((old_build + 1))
new=${version}r$build
branch=$(git branch --show-current)
today=$(date +%Y-%m-%d)

# Files that hold keys or passwords must never reach a commit.
check_secrets() {
    local files
    files=$(git status --porcelain -uall | cut -c4- | sed 's/.* -> //' | tr -d '"' \
        | grep -iE '\.(p8|p12|pem|key|crt|cer|mobileprovision)$|(^|/)\.env|(^|/)(credentials|secrets?)\.' || true)
    [ -z "$files" ] || fail "These files look like keys or passwords and must not be committed:"$'\n'"$files"
}

# Fingerprint of everything that would be committed, without touching the index
snapshot() {
    local index
    index=$(mktemp -u "${TMPDIR:-/tmp}/release-index.XXXXXX")
    GIT_INDEX_FILE=$index git read-tree HEAD
    GIT_INDEX_FILE=$index git add -A
    # A whole key has a line of Base64 after its first line. The tests only have made-up ones.
    if GIT_INDEX_FILE=$index git diff --cached HEAD | grep -A1 -E '^\+-----BEGIN [A-Z0-9 ]*PRIVATE KEY' | grep -qE '^\+[A-Za-z0-9+/=]{30,}$'; then rm -f "$index"; return 1; fi
    GIT_INDEX_FILE=$index git write-tree
    rm -f "$index"
}

security find-identity -v -p codesigning | grep "Developer ID Application: .*($team)" > /dev/null \
    || fail "The certificate \"Developer ID Application\" is missing. Create it in Xcode under Settings › Accounts › Manage Certificates."
[ -n "$branch" ] || fail "No branch is checked out."
check_secrets
snapshot > /dev/null || fail "A private key is about to be committed."
git fetch -q --tags origin || fail "GitHub cannot be reached."
if git rev-parse -q --verify "refs/remotes/origin/$branch" > /dev/null; then
    git merge-base --is-ancestor "origin/$branch" HEAD || fail "GitHub has newer commits on $branch. Run git pull first."
fi
[ "$dry" = 1 ] || xcrun notarytool history --keychain-profile "$notary" > /dev/null 2>&1 \
    || fail "The keychain profile $notary is missing or Apple cannot be reached. Create it: xcrun notarytool store-credentials $notary"
if [ "$mode" = release ]; then
    [ "$branch" = main ] || fail "A release is made on the branch main only, this is $branch."
    [ "$(printf '%s\n' "$old_version" "$version" | sort -V | tail -1)" = "$version" ] || fail "$version is older than $old_version."
    ! git rev-parse -q --verify "refs/tags/v$version" > /dev/null || fail "Version $version already exists."
    grep -q '^## Unreleased$' CHANGELOG.md || fail "CHANGELOG.md needs a section \"## Unreleased\" that says what is new."
    gh auth status > /dev/null 2>&1 || fail "Not signed in to GitHub: gh auth login"
fi
tools/nebula.sh

# Ask now instead of after minutes of building. Later the script checks that nothing has changed in the meantime.
echo "$name $new on branch $branch will be committed and pushed with these files:"
git status --short -uall | sed 's/^/  /'
echo "   M project.yml (version number)"
if [ -z "$message" ] && [ -n "$(git status --porcelain)" ] && [ "$mode" = build ]; then
    read -r -p "What changed? (commit message, Return for \"Build $new\") " message || true
fi
if [ "$mode" = release ]; then message=${message:-Release $version}; else message=${message:-Build $new}; fi
if [ "$dry" = 1 ]; then
    echo "Rehearsal: nothing will be installed, committed or uploaded."
else
    read -r -p "Commit as \"$message\"? [y/N] " answer || answer=
    case $answer in y | Y | yes) ;; *) echo "Nothing has changed."; exit 1 ;; esac
fi

# MARK: Number

set_number() {
    sed -i '' -e "s/\(^ *MARKETING_VERSION: \).*/\1\"$1\"/" -e "s/\(^ *CURRENT_PROJECT_VERSION: \).*/\1\"$2\"/" project.yml
}
# Until the new build is installed, any error brings back the old number.
used=0
finish() {
    local status=$?
    trap - EXIT
    if [ $used = 0 ]; then
        set_number "$old_version" "$old_build"
        [ "$mode" != release ] || sed -i '' "s/^## $version – $today\$/## Unreleased/" CHANGELOG.md
        xcodegen generate -q 2> /dev/null || true
    fi
    exit $status
}
trap finish EXIT
trap 'pkill -P $$ || true; exit 130' INT TERM
set_number "$version" "$build"
[ "$mode" != release ] || sed -i '' "s/^## Unreleased\$/## $version – $today/" CHANGELOG.md
xcodegen generate -q || fail "The Xcode project could not be generated from project.yml."
before=$(snapshot)

# MARK: Tests and build

step "Testing and building $new"
# Logic, app and release build at the same time, each in a folder of its own
(exec swift test --package-path ViaduktKit > "$out/tests-kit.log" 2>&1) & kit_job=$!
(exec xcodebuild test -project $name.xcodeproj -scheme $name -destination "platform=macOS" -derivedDataPath build/debug \
    -skip-testing:ViaduktTests/Screenshots CODE_SIGNING_ALLOWED=NO > "$out/tests-app.log" 2>&1) & app_job=$!
# Developer ID for local builds too: only then does the helper trust the app.
# Without the debug entitlement get-task-allow, or other programs could read the key from the running app.
(exec xcodebuild build -project $name.xcodeproj -scheme $name -configuration Release -destination "generic/platform=macOS" \
    -derivedDataPath "$out/mac" DEVELOPMENT_TEAM="$team" ONLY_ACTIVE_ARCH=NO CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=Developer ID Application" \
    PROVISIONING_PROFILE_SPECIFIER= CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO OTHER_CODE_SIGN_FLAGS=--timestamp > "$out/mac.log" 2>&1) & mac_job=$!

tests=0
count_tests() { # process, log
    local passed
    wait "$1" || { grep -E "error:|✘" "$2" | sort -u | head -10 >&2 || true; fail "Tests failed, log in $2"; }
    passed=$(sed -n 's/.*Test run with \([0-9]*\) tests.* passed.*/\1/p' "$2" | tail -1)
    [ "${passed:-0}" -gt 0 ] || fail "No tests have run, log in $2"
    tests=$((tests + passed))
}
count_tests $kit_job "$out/tests-kit.log"
count_tests $app_job "$out/tests-app.log"
wait $mac_job || { grep -E "error:" "$out/mac.log" | sort -u | head -5 >&2 || true; fail "Building or signing failed, log in $out/mac.log"; }

# Every text in the code needs a German translation. The compiler lists every text it finds.
find "$out/mac/Build/Intermediates.noindex" -name '*.stringsdata' -path "*/$name.build/Objects-normal/*" -print0 \
    | xargs -0 jq '.tables.Localizable[]?.key' | sort -u > "$out/texts"
[ -s "$out/texts" ] || fail "The compiler has not listed any texts."
jq '.strings | to_entries[] | select(.value.shouldTranslate == false or .value.localizations.de != null) | .key' App/Resources/Localizable.xcstrings | sort -u > "$out/translated"
missing=$(comm -23 "$out/texts" "$out/translated")
[ -z "$missing" ] || fail "No German translation in App/Resources/Localizable.xcstrings for:"$'\n'"$missing"

# Reads version, bundle ID and signatures from the finished app.
info() { plutil -extract "$2" raw "$1"; }
app=$out/mac/Build/Products/Release/$name.app
contents=$app/Contents
developer_id() { # program, bundle ID
    local details
    details=$(codesign -dvv --entitlements - "$1" 2>&1)
    [[ $details == *"Identifier=$2"$'\n'* && $details == *"Authority=Developer ID Application: "* && $details == *"TeamIdentifier=$team"* \
        && $details == *"(runtime)"* && $details == *"Timestamp="* && $details != *get-task-allow* ]] \
        || fail "$1 is not signed as $2 with Developer ID, hardened runtime and timestamp."
}
codesign --verify --strict --deep --all-architectures "$app" || fail "The signature of $app is not valid."
[ "$(info "$contents/Info.plist" CFBundleShortVersionString)r$(info "$contents/Info.plist" CFBundleVersion)" = "$new" ] || fail "$app is not version $new."
[ "$(info "$contents/Info.plist" CFBundleIdentifier)" = $bundle ] || fail "$app has the wrong bundle ID."
developer_id "$app" $bundle
developer_id "$contents/MacOS/ViaduktHelper" $bundle.helper
[ "$("$contents/MacOS/$name" -V)" = "$name $new" ] || fail "$app does not print its version with -V."
[ "$("$contents/MacOS/ViaduktHelper" -V)" = "ViaduktHelper $new" ] || fail "The helper does not print its version with -V."
[ "$(info "$contents/Library/LaunchDaemons/$bundle.helper.plist" Label)" = $bundle.helper ] || fail "The launchd file of the helper is missing."
for program in nebula nebula-cert; do
    cmp -s "build/nebula/$program" "$contents/Helpers/$program" || fail "$program in the app is not the one from its makers."
done
[ -f "$contents/Resources/Nebula/LICENSE" ] || fail "The license of Nebula is missing in the app."
for program in "MacOS/$name" MacOS/ViaduktHelper Helpers/nebula Helpers/nebula-cert; do
    archs=$(lipo -archs "$contents/$program")
    [[ $archs == *arm64* && $archs == *x86_64* ]] || fail "$program does not run on every Mac, only on $archs."
done
signature="Developer ID"

# MARK: Apple

package=$out/$name-$new
dmg=$package/$name-$new.dmg
notarize() { # file, name of the log
    local log=$out/notary-${2// /-}.log id
    step "Apple checks the $2"
    xcrun notarytool submit "$1" --keychain-profile "$notary" --wait --timeout 30m > "$log" 2>&1 || true
    grep -q "status: Accepted" "$log" && return
    id=$(sed -n 's/^ *id: //p' "$log" | head -1)
    [ -z "$id" ] || xcrun notarytool log "$id" --keychain-profile "$notary" >> "$log" 2>&1 || true
    fail "Apple has not accepted the $2, log in $log"
}
# Every build, not only a release: macOS demands it from apps with a launch daemon.
if [ "$dry" = 0 ]; then
    rm -f "$out/app.zip"
    ditto -c -k --keepParent "$app" "$out/app.zip"
    notarize "$out/app.zip" app
    xcrun stapler staple -q "$app" || fail "The ticket could not be attached to the app."
    spctl --assess --type execute "$app" || fail "macOS does not accept the app."
    signature="$signature, notarized"
else
    signature="$signature, not notarized (rehearsal)"
fi
if [ "$mode" = release ]; then
    step "Packing"
    rm -rf "$package" "$out/image"
    mkdir -p "$package" "$out/image"
    ditto "$app" "$out/image/$name.app"
    ln -s /Applications "$out/image/Applications"
    hdiutil create -quiet -volname "$name $new" -fs HFS+ -format UDZO -srcfolder "$out/image" "$dmg" || fail "The disk image could not be created."
    rm -rf "$out/image"
    codesign --force --sign "Developer ID Application" --timestamp --identifier $bundle.dmg "$dmg" || fail "The disk image could not be signed."
    if [ "$dry" = 0 ]; then
        notarize "$dmg" "disk image"
        xcrun stapler staple -q "$dmg" || fail "The ticket could not be attached to the disk image."
        spctl --assess --type open --context context:primary-signature "$dmg" || fail "macOS does not accept the disk image."
    fi
    hdiutil verify -quiet "$dmg" || fail "The disk image is damaged."
    (cd "$package" && shasum -a 256 "$name-$new.dmg" > "$name-$new.dmg.sha256")
fi

# MARK: Install

running() { pgrep -f "^$mac_app/Contents/MacOS/$name" > /dev/null; }
install_mac() {
    local new_app=$mac_app.new restart=0 deadline
    if [ -e "$mac_app" ]; then
        [ "$(info "$mac_app/Contents/Info.plist" CFBundleIdentifier || true)" = $bundle ] || fail "$mac_app is a different app, nothing was installed."
    fi
    if running; then
        restart=1
        # Asks the app to quit like the menu does, so that it can disconnect first.
        osascript -l JavaScript -e "ObjC.import('AppKit'); \$.NSRunningApplication.runningApplicationsWithBundleIdentifier('$bundle').js
            .filter(app => ObjC.unwrap(app.bundleURL.path) == '$mac_app').forEach(app => app.terminate)" > /dev/null
        deadline=$((SECONDS + 15))
        while running && [ $SECONDS -lt $deadline ]; do sleep 0.2; done
        ! running || fail "$name is still running, nothing was installed."
    fi
    # Copy completely first, then swap. If copying fails, the old version stays.
    rm -rf "$new_app"
    ditto "$app" "$new_app" || { rm -rf "$new_app"; fail "Copying to /Applications failed."; }
    rm -rf "$mac_app"
    mv "$new_app" "$mac_app"
    [ $restart = 0 ] || open "$mac_app"
}
if [ "$dry" = 1 ]; then
    installed="no (rehearsal)"
else
    step "Installing"
    install_mac
    used=1
    installed="yes, $mac_app"
fi

# MARK: Commit and upload

if [ "$dry" = 1 ]; then
    uploaded="no (rehearsal)"
else
    check_secrets
    [ "$(snapshot)" = "$before" ] || fail "Files have changed while building, so nothing was committed. $new is installed. Start again."
    git add -A
    git commit -q -m "$message" || fail "The commit failed, $new is installed."
    if [ "$mode" = release ]; then
        git tag -a "v$version" -m "$name $version"
        git push -q --atomic -u origin "$branch" "v$version" \
            || fail "Committed, but not uploaded. Catch up with: git push --atomic origin $branch v$version, then create the release on GitHub with the files in $package"
        awk -v heading="## $version " 'index($0, heading) == 1 { on = 1; next } /^## / { on = 0 } on' CHANGELOG.md > "$out/notes.md"
        gh release create "v$version" "$package"/* --verify-tag --title "$name $version" --notes-file "$out/notes.md" > /dev/null \
            || fail "Commit and tag are on GitHub, the release is missing. Catch up with: gh release create v$version $package/* --verify-tag --notes-file $out/notes.md"
        uploaded="yes, $branch and release v$version"
    else
        git push -q -u origin "$branch" || fail "Committed, but not uploaded. Catch up with: git push -u origin $branch"
        uploaded="yes, $branch"
    fi
fi

# MARK: Report

echo
echo "$name $new"
echo "  Tests      $tests passed"
echo "  Signature  $signature"
echo "  Installed  $installed"
echo "  Uploaded   $uploaded"
[ "$mode" != release ] || echo "  Package    $package"
