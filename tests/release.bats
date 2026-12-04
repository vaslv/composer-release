#!/usr/bin/env bats
# Run: bats tests/release.bats  (https://bats-core.readthedocs.io)
#
# Each test runs bin/release inside a throwaway git repo (with a bare repo as
# origin where pushing matters), so the suite needs git + bash, plus `script`
# (util-linux) to give the interactive tests a real terminal. The script never
# shells out to composer, so there is nothing to stub.

setup() {
    TMP_BASE="$(mktemp -d)"
    TMP_REPO="$TMP_BASE/repo"
    ORIGIN="$TMP_BASE/origin.git"
    mkdir "$TMP_REPO"
    cd "$TMP_REPO"
    git init -q -b main .
    git config user.email test@example.com
    git config user.name test
    printf '{"name":"acme/app"}\n' > composer.json
    git add -A
    git commit -qm init

    RELEASE="$BATS_TEST_DIRNAME/../bin/release"

    # Container detection probes /.dockerenv and friends; point it at an empty
    # fake root so the suite behaves the same on a host and inside Docker.
    export _RELEASE_TEST_ROOT="$TMP_BASE/root"
    mkdir -p "$_RELEASE_TEST_ROOT"
    unset LARAVEL_SAIL
}

teardown() {
    rm -rf "$TMP_BASE"
}

# Runs the script with a real terminal on stdin; $1 is the typed input.
run_tty() {
    local input="$1"
    shift
    local cmd="$RELEASE"
    local arg
    for arg in "$@"; do
        cmd+=" $(printf '%q' "$arg")"
    done
    run bash -c 'printf "%b" "$1" | script -qec "$2" /dev/null' _ "$input" "$cmd"
}

# Runs the script with no terminal: stdin is /dev/null, as for an agent or CI.
run_notty() {
    run "$RELEASE" "$@" </dev/null
}

with_origin() {
    git init -q --bare -b main "$ORIGIN"
    git remote add origin "$ORIGIN"
    git push -q origin main
}

origin_has_tag() {
    git --git-dir="$ORIGIN" rev-parse -q --verify "refs/tags/$1" >/dev/null
}

has_tag() {
    git rev-parse -q --verify "refs/tags/$1" >/dev/null
}

# A bare `! cmd` never fails a bats test, so negations live in functions.
no_tag() {
    ! has_tag "$1"
}

origin_lacks_tag() {
    ! origin_has_tag "$1"
}

tag_message() {
    git tag -l --format='%(contents)' "$1"
}

commit_version_field() {
    printf '{"name":"acme/app","version":"%s"}\n' "$1" > composer.json
    git add composer.json
    git commit -qm 'track version field'
}

# --- version detection -------------------------------------------------------

@test "picks highest version across v-prefixed and bare tags" {
    git tag 2.0.0
    git tag v0.1.0
    run_notty --bump=patch --yes
    [ "$status" -eq 0 ]
    [[ "$output" == *"Current version: 2.0.0"* ]]
    has_tag 2.0.1
}

@test "numeric (not lexical) ordering: 1.10.0 beats 1.9.0, prefix preserved" {
    git tag v1.9.0
    git tag v1.10.0
    run_notty --bump=patch --yes
    [ "$status" -eq 0 ]
    [[ "$output" == *"Current version: v1.10.0"* ]]
    has_tag v1.10.1
}

@test "no tags falls back to 0.0.0" {
    run_notty --bump=minor --yes
    [ "$status" -eq 0 ]
    [[ "$output" == *"Starting from 0.0.0"* ]]
    has_tag 0.1.0
}

@test "tags with leading-zero components are ignored, not crashing" {
    git tag v1.0.08
    run_notty --bump=patch --yes
    [ "$status" -eq 0 ]
    [[ "$output" == *"Starting from 0.0.0"* ]]
    [[ "$output" != *"value too great for base"* ]]
    has_tag 0.0.1
}

@test "refuses to run on detached HEAD" {
    git checkout -q --detach
    run_notty --bump=patch --yes
    [ "$status" -ne 0 ]
    [[ "$output" == *"detached HEAD"* ]]
}

@test "refuses a dirty working tree" {
    echo change >> composer.json
    run_notty --bump=patch --yes
    [ "$status" -ne 0 ]
    [[ "$output" == *"working tree is dirty"* ]]
}

# --- tag-only release --------------------------------------------------------

@test "release is tag-only: no commit, working tree untouched" {
    git tag v0.1.0
    head_before="$(git rev-parse HEAD)"
    count_before="$(git rev-list --count HEAD)"
    run_notty --bump=patch --yes
    [ "$status" -eq 0 ]
    [[ "$output" == *"Nothing in the working tree changed"* ]]
    has_tag v0.1.1
    [ "$(git rev-parse HEAD)" = "$head_before" ]
    [ "$(git rev-list --count HEAD)" = "$count_before" ]
    [ -z "$(git status --porcelain)" ]
}

@test "a committed version field is warned about, never rewritten" {
    commit_version_field 0.1.0
    git tag v0.1.0
    head_before="$(git rev-parse HEAD)"
    before="$(cat composer.json)"
    run_notty --bump=patch --yes
    [ "$status" -eq 0 ]
    [[ "$output" == *'still commits a "version" field'* ]]
    has_tag v0.1.1
    [ "$(cat composer.json)" = "$before" ]
    [ "$(git rev-parse HEAD)" = "$head_before" ]
    [ -z "$(git status --porcelain)" ]
}

@test "a repo without composer.json releases without a stray grep error" {
    git rm -q composer.json
    git commit -qm 'drop composer.json'
    git tag v0.1.0
    run_notty --bump=patch --yes
    [ "$status" -eq 0 ]
    [[ "$output" != *"No such file"* ]]
    has_tag v0.1.1
}

# --- tag message -------------------------------------------------------------

@test "tag message defaults to the tag itself, with a one-time hint" {
    git tag v0.1.0
    run_notty --bump=patch --yes
    [ "$status" -eq 0 ]
    [ "$(tag_message v0.1.1)" = "v0.1.1" ]
    [[ "$output" == *"release.tagMessage is not set"* ]]
    [[ "$output" == *"git config release.tagMessage 'Release {tag}'"* ]]
    [ "$(grep -c 'release.tagMessage is not set' <<<"$output")" -eq 1 ]
}

@test "a configured template is applied, {tag} replaced, no hint" {
    git tag v0.1.0
    git config release.tagMessage 'Release {tag} 🎉'
    run_notty --bump=patch --yes
    [ "$status" -eq 0 ]
    [ "$(tag_message v0.1.1)" = "Release v0.1.1 🎉" ]
    [[ "$output" != *"release.tagMessage is not set"* ]]
}

@test "a template without the placeholder is used verbatim" {
    git tag v0.1.0
    git config release.tagMessage 'ship it'
    run_notty --bump=patch --yes
    [ "$status" -eq 0 ]
    [ "$(tag_message v0.1.1)" = "ship it" ]
}

@test "a template is never evaluated: substitutions stay literal" {
    git tag v0.1.0
    git config release.tagMessage 'Release {tag} $(touch pwned) `touch pwned2` $HOME'
    run_notty --bump=patch --yes
    [ "$status" -eq 0 ]
    [ "$(tag_message v0.1.1)" = 'Release v0.1.1 $(touch pwned) `touch pwned2` $HOME' ]
    [ ! -e pwned ]
    [ ! -e pwned2 ]
}

# --- non-interactive mode (no TTY) --------------------------------------------

@test "no TTY and no flags: clear error naming the missing flags, nothing created" {
    git tag 0.1.0
    run_notty
    [ "$status" -eq 2 ]
    [[ "$output" == *"no terminal to ask on"* ]]
    [[ "$output" == *$'\n  --bump=patch|minor|major or --set-version=X.Y.Z'* ]]
    [[ "$output" == *$'\n  --yes'* ]]
    [ "$(git tag -l)" = "0.1.0" ]
}

@test "no TTY with --bump but without --yes is refused" {
    git tag 0.1.0
    run_notty --bump=patch
    [ "$status" -eq 2 ]
    [[ "$output" == *$'\n  --yes'* ]]
    [[ "$output" != *$'\n  --bump=patch|minor|major'* ]]
    no_tag 0.1.1
}

@test "no TTY with --yes but no version choice is refused" {
    git tag 0.1.0
    run_notty --yes
    [ "$status" -eq 2 ]
    [[ "$output" == *$'\n  --bump=patch|minor|major or --set-version=X.Y.Z'* ]]
    [[ "$output" != *$'\n  --yes'* ]]
    no_tag 0.1.1
}

@test "--bump=minor --yes releases without a terminal" {
    git tag 0.1.3
    run_notty --bump=minor --yes
    [ "$status" -eq 0 ]
    has_tag 0.2.0
}

@test "short and space-separated flag forms work" {
    git tag 0.1.0
    run_notty -y --bump patch
    [ "$status" -eq 0 ]
    has_tag 0.1.1

    run_notty --set-version 0.5.0 --yes --no-interaction
    [ "$status" -eq 0 ]
    has_tag 0.5.0
}

@test "a value flag at the end without its value is a usage error" {
    run_notty --yes --bump
    [ "$status" -eq 2 ]
    [[ "$output" == *"--bump needs a value"* ]]

    run_notty --yes --set-version
    [ "$status" -eq 2 ]
    [[ "$output" == *"--set-version needs a value"* ]]
    [ -z "$(git tag -l)" ]
}

@test "--bump=major --yes bumps major" {
    git tag 1.4.2
    run_notty --bump major --yes
    [ "$status" -eq 0 ]
    has_tag 2.0.0
}

@test "--set-version releases exactly that version with the repo's prefix" {
    git tag v0.1.0
    run_notty --set-version=1.2.3 --yes
    [ "$status" -eq 0 ]
    has_tag v1.2.3
}

@test "--set-version of an existing version is rejected before any mutation" {
    git tag 0.1.0
    run_notty --set-version=0.1.0 --yes
    [ "$status" -ne 0 ]
    [[ "$output" == *"already exists"* ]]
    [ "$(git tag -l)" = "0.1.0" ]
}

@test "invalid flag values and combinations are usage errors" {
    run_notty --bump=huge --yes
    [ "$status" -eq 2 ]
    [[ "$output" == *"--bump must be patch, minor or major"* ]]

    run_notty --set-version=v1.2.3 --yes
    [ "$status" -eq 2 ]
    [[ "$output" == *"without a prefix"* ]]

    run_notty --set-version=1.02.3 --yes
    [ "$status" -eq 2 ]

    run_notty --bump=patch --set-version=1.2.3 --yes
    [ "$status" -eq 2 ]
    [[ "$output" == *"mutually exclusive"* ]]

    run_notty --bump=patch --yes --push --no-push
    [ "$status" -eq 2 ]
    [[ "$output" == *"--push and --no-push are mutually exclusive"* ]]

    run_notty --bogus
    [ "$status" -eq 2 ]
    [[ "$output" == *"unknown option: --bogus"* ]]

    [ -z "$(git tag -l)" ]
}

@test "--help prints usage and exits 0" {
    run_notty --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"--bump=patch|minor|major"* ]]
    [[ "$output" == *"--allow-container-push"* ]]
}

@test "no TTY on a non-main branch needs --yes" {
    git tag 0.1.0
    git checkout -q -b feature
    run_notty --bump=patch
    [ "$status" -eq 2 ]
    no_tag 0.1.1

    run_notty --bump=patch --yes
    [ "$status" -eq 0 ]
    has_tag 0.1.1
}

@test "no TTY without --push: tag only, exact push command in the summary" {
    with_origin
    git tag 0.1.0
    run_notty --bump=patch --yes
    [ "$status" -eq 0 ]
    has_tag 0.1.1
    origin_lacks_tag 0.1.1
    [[ "$output" == *"Release summary"* ]]
    [[ "$output" == *"tag:     0.1.1"* ]]
    [[ "$output" == *"commit:  $(git rev-parse HEAD)"* ]]
    [[ "$output" == *"pushed:  no (no --push given)"* ]]
    [[ "$output" == *"push:    git push --atomic origin main 0.1.1"* ]]
}

@test "--push pushes the branch and the tag atomically" {
    with_origin
    echo more > file.txt
    git add file.txt
    git commit -qm 'not on origin yet'
    run_notty --bump=minor --yes --push
    [ "$status" -eq 0 ]
    origin_has_tag 0.1.0
    [ "$(git --git-dir="$ORIGIN" rev-parse main)" = "$(git rev-parse HEAD)" ]
    [[ "$output" == *"pushed:  yes"* ]]
    [[ "$output" == *"push:    git push --atomic origin main 0.1.0"* ]]
}

@test "--no-push never pushes" {
    with_origin
    run_notty --bump=patch --yes --no-push
    [ "$status" -eq 0 ]
    has_tag 0.0.1
    origin_lacks_tag 0.0.1
    [[ "$output" == *"pushed:  no (--no-push given)"* ]]
}

@test "-n forces non-interactive mode even on a terminal" {
    git tag 0.1.0
    run_tty '' -n
    [ "$status" -eq 2 ]
    [[ "$output" == *"no terminal to ask on"* ]]
    no_tag 0.1.1
}

@test "the summary goes to stdout, progress and warnings to stderr" {
    with_origin
    run bash -c '"$1" --bump=patch --yes </dev/null 2>/dev/null' _ "$RELEASE"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Release summary"* ]]
    [[ "$output" == *"push:    git push --atomic origin main 0.0.1"* ]]
    [[ "$output" != *"warning:"* ]]
    [[ "$output" != *"Created tag"* ]]
}

@test "the printed push command is shell-escaped" {
    with_origin
    git checkout -q -b 'feat/a&b'
    run_notty --bump=patch --yes
    [ "$status" -eq 0 ]
    [[ "$output" == *'push:    git push --atomic origin feat/a\&b 0.0.1'* ]]
}

@test "--push without an origin remote is refused before tagging" {
    run_notty --bump=patch --yes --push
    [ "$status" -eq 2 ]
    [[ "$output" == *"no 'origin' remote"* ]]
    [ -z "$(git tag -l)" ]
}

@test "a rejected push still prints the summary, with undo, and exits 1" {
    with_origin
    printf '#!/bin/sh\necho rejected-by-hook >&2\nexit 1\n' > "$ORIGIN/hooks/pre-receive"
    chmod +x "$ORIGIN/hooks/pre-receive"
    run_notty --bump=patch --yes --push
    [ "$status" -eq 1 ]
    has_tag 0.0.1
    origin_lacks_tag 0.0.1
    [[ "$output" == *"pushed:  no (push FAILED — tag 0.0.1 exists only locally)"* ]]
    [[ "$output" == *"push:    git push --atomic origin main 0.0.1"* ]]
    [[ "$output" == *"undo:    git tag -d 0.0.1"* ]]
}

@test "without origin the summary says there is nothing to push" {
    run_notty --bump=patch --yes
    [ "$status" -eq 0 ]
    [[ "$output" == *"pushed:  no (no 'origin' remote configured)"* ]]
    [[ "$output" != *"push:    "* ]]
}

# --- branch vs origin ------------------------------------------------------

@test "a branch that diverged from origin is refused before tagging" {
    with_origin
    git clone -q "$ORIGIN" "$TMP_BASE/other"
    git -C "$TMP_BASE/other" -c user.email=o@example.com -c user.name=o commit -q --allow-empty -m theirs
    git -C "$TMP_BASE/other" push -q origin main
    git commit -q --allow-empty -m ours
    run_notty --bump=patch --yes --push
    [ "$status" -ne 0 ]
    [[ "$output" == *"diverged from origin/main"* ]]
    [ -z "$(git tag -l)" ]
}

@test "a branch behind origin is refused before tagging" {
    with_origin
    git clone -q "$ORIGIN" "$TMP_BASE/other"
    git -C "$TMP_BASE/other" -c user.email=o@example.com -c user.name=o commit -q --allow-empty -m theirs
    git -C "$TMP_BASE/other" push -q origin main
    run_notty --bump=patch --yes
    [ "$status" -ne 0 ]
    [[ "$output" == *"behind origin/main"* ]]
    [ -z "$(git tag -l)" ]
}

@test "a branch not on origin yet is released and pushed" {
    with_origin
    git checkout -q -b release-branch
    run_notty --bump=patch --yes --push
    [ "$status" -eq 0 ]
    origin_has_tag 0.0.1
    git --git-dir="$ORIGIN" rev-parse -q --verify refs/heads/release-branch
}

@test "unreachable origin without a terminal: refused before tagging" {
    with_origin
    git fetch -q origin
    mv "$ORIGIN" "$ORIGIN.gone"
    run_notty --bump=patch --yes
    [ "$status" -eq 1 ]
    [[ "$output" == *"could not fetch tags from origin"* ]]
    [ -z "$(git tag -l)" ]
}

@test "unreachable origin with --push on a terminal: refused before tagging" {
    with_origin
    mv "$ORIGIN" "$ORIGIN.gone"
    run_tty '1\ny\n' --push
    [ "$status" -eq 1 ]
    [[ "$output" == *"could not fetch"* ]]
    [ -z "$(git tag -l)" ]
}

@test "unreachable origin, terminal, no --push: warns the check is skipped, then asks" {
    with_origin
    git update-ref -d refs/remotes/origin/main 2>/dev/null || true
    mv "$ORIGIN" "$ORIGIN.gone"
    run_tty '1\ny\nn\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"behind/diverged is NOT checked"* ]]
    has_tag 0.0.1
}

@test "unreachable origin, terminal: a stale origin/main still catches behind" {
    with_origin
    git clone -q "$ORIGIN" "$TMP_BASE/other"
    git -C "$TMP_BASE/other" -c user.email=o@example.com -c user.name=o commit -q --allow-empty -m theirs
    git -C "$TMP_BASE/other" push -q origin main
    git fetch -q origin
    mv "$ORIGIN" "$ORIGIN.gone"
    run_tty '1\ny\n'
    [ "$status" -ne 0 ]
    [[ "$output" == *"checking against the last fetched origin/main"* ]]
    [[ "$output" == *"behind origin/main"* ]]
    [ -z "$(git tag -l)" ]
}

@test "a tag that already exists on origin is not reused" {
    with_origin
    git clone -q "$ORIGIN" "$TMP_BASE/other"
    git -C "$TMP_BASE/other" tag 0.3.0
    git -C "$TMP_BASE/other" push -q origin 0.3.0
    run_notty --bump=patch --yes
    [ "$status" -eq 0 ]
    has_tag 0.3.1
}

# --- container ---------------------------------------------------------------

@test "container (LARAVEL_SAIL): --push is refused before anything is created" {
    with_origin
    LARAVEL_SAIL=1 run_notty --bump=patch --yes --push
    [ "$status" -eq 2 ]
    [[ "$output" == *"inside a container"* ]]
    [ -z "$(git tag -l)" ]
}

@test "container (/.dockerenv): tag created, push command printed for the host" {
    with_origin
    touch "$_RELEASE_TEST_ROOT/.dockerenv"
    run_notty --bump=patch --yes
    [ "$status" -eq 0 ]
    has_tag 0.0.1
    origin_lacks_tag 0.0.1
    [[ "$output" == *"pushed:  no (running inside a container"* ]]
    [[ "$output" == *"push:    git push --atomic origin main 0.0.1"* ]]
}

@test "container (/proc/1/cgroup): interactive run never offers to push" {
    with_origin
    mkdir -p "$_RELEASE_TEST_ROOT/proc/1"
    echo '12:memory:/docker/0123abcd' > "$_RELEASE_TEST_ROOT/proc/1/cgroup"
    run_tty '1\ny\ny\n'
    [ "$status" -eq 0 ]
    [[ "$output" != *"Push to origin now?"* ]]
    has_tag 0.0.1
    origin_lacks_tag 0.0.1
    [[ "$output" == *"running inside a container"* ]]
}

@test "container (podman /run/.containerenv, kubepods cgroup) is detected" {
    with_origin
    mkdir -p "$_RELEASE_TEST_ROOT/run"
    touch "$_RELEASE_TEST_ROOT/run/.containerenv"
    run_notty --bump=patch --yes --push
    [ "$status" -eq 2 ]
    [[ "$output" == *"inside a container"* ]]

    rm "$_RELEASE_TEST_ROOT/run/.containerenv"
    mkdir -p "$_RELEASE_TEST_ROOT/proc/1"
    echo '1:name=systemd:/kubepods/besteffort/pod1' > "$_RELEASE_TEST_ROOT/proc/1/cgroup"
    run_notty --bump=patch --yes --push
    [ "$status" -eq 2 ]
    [[ "$output" == *"inside a container"* ]]
    [ -z "$(git tag -l)" ]
}

@test "container + --allow-container-push on a terminal: the push question comes back" {
    with_origin
    touch "$_RELEASE_TEST_ROOT/.dockerenv"
    run_tty '1\ny\ny\n' --allow-container-push
    [ "$status" -eq 0 ]
    [[ "$output" == *"Push to origin now?"* ]]
    origin_has_tag 0.0.1
}

@test "a host cgroup file is not mistaken for a container" {
    with_origin
    mkdir -p "$_RELEASE_TEST_ROOT/proc/1"
    echo '0::/init.scope' > "$_RELEASE_TEST_ROOT/proc/1/cgroup"
    run_notty --bump=patch --yes --push
    [ "$status" -eq 0 ]
    origin_has_tag 0.0.1
}

@test "container: --allow-container-push --push does push" {
    with_origin
    touch "$_RELEASE_TEST_ROOT/.dockerenv"
    LARAVEL_SAIL=1 run_notty --bump=patch --yes --push --allow-container-push
    [ "$status" -eq 0 ]
    origin_has_tag 0.0.1
    [[ "$output" == *"pushed:  yes"* ]]
}

# --- interactive mode (TTY) --------------------------------------------------

@test "interactive: pick minor, confirm, decline push" {
    with_origin
    git tag 0.1.0
    git push -q origin 0.1.0
    run_tty '2\ny\nn\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Select next version"* ]]
    [[ "$output" == *"Push to origin now?"* ]]
    has_tag 0.2.0
    origin_lacks_tag 0.2.0
    [[ "$output" == *"pushed:  no (declined)"* ]]
}

@test "interactive: accept push" {
    with_origin
    run_tty '1\ny\ny\n'
    [ "$status" -eq 0 ]
    origin_has_tag 0.0.1
    [[ "$output" == *"pushed:  yes"* ]]
}

@test "interactive: major and a valid custom version" {
    git tag v1.2.3
    run_tty '3\ny\n'
    [ "$status" -eq 0 ]
    has_tag v2.0.0

    run_tty '4\n7.0.0\ny\n'
    [ "$status" -eq 0 ]
    has_tag v7.0.0
}

@test "interactive: an invalid choice or invalid custom version creates nothing" {
    git tag 0.1.0
    run_tty '9\n'
    [ "$status" -ne 0 ]
    [[ "$output" == *"invalid choice"* ]]

    run_tty '4\nabc\n'
    [ "$status" -ne 0 ]
    [[ "$output" == *"invalid semver"* ]]
    [ "$(git tag -l)" = "0.1.0" ]
}

@test "interactive: end of input at a prompt is a no" {
    git tag 0.1.0
    run_tty '1\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Aborted"* ]]
    [ "$(git tag -l)" = "0.1.0" ]
}

@test "interactive: q quits without creating anything" {
    git tag 0.1.0
    run_tty 'q\n'
    [ "$status" -eq 0 ]
    [ "$(git tag -l)" = "0.1.0" ]
}

@test "interactive: declining Proceed creates nothing" {
    git tag 0.1.0
    run_tty '1\nn\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Aborted"* ]]
    [ "$(git tag -l)" = "0.1.0" ]
}

@test "interactive: custom entry of an existing version is rejected" {
    git tag v0.1.0
    run_tty '4\n0.1.0\n'
    [ "$status" -ne 0 ]
    [[ "$output" == *"already exists"* ]]
    [ "$(git tag -l)" = "v0.1.0" ]
}

@test "interactive: flags skip their questions" {
    with_origin
    run_tty '' --bump=patch --yes --push
    [ "$status" -eq 0 ]
    [[ "$output" != *"Select next version"* ]]
    [[ "$output" != *"Proceed?"* ]]
    [[ "$output" != *"Push to origin now?"* ]]
    origin_has_tag 0.0.1
}

@test "interactive: non-main branch asks, and no answer stops" {
    git checkout -q -b feature
    run_tty 'n\n'
    [ "$status" -ne 0 ]
    [[ "$output" == *"(not main). Continue?"* ]]
    [ -z "$(git tag -l)" ]
}

@test "interactive: non-main branch, y continues; --yes skips the question" {
    git checkout -q -b feature
    run_tty 'y\n1\ny\n'
    [ "$status" -eq 0 ]
    has_tag 0.0.1

    run_tty '' --bump=patch --yes
    [ "$status" -eq 0 ]
    [[ "$output" != *"(not main)"* ]]
    has_tag 0.0.2
}
