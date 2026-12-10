#!/bin/bash
# The build-and-retry loop of reusable-docker-build.yml, as it is written
# there, run with a docker that fails the way the test says.
#
#   tests/docker-build-retry.test.sh [reusable-docker-build.yml]
#
# The loop is cut out of the workflow file itself, so what is tested is what
# runs. Why it exists: a build that BuildKit never started ("forwarding Ping:
# no such job") has to be started again without using up a build attempt,
# and nothing else may get that free start.
yml="${1:-$(cd "$(dirname "$0")/.." && pwd)/.github/workflows/reusable-docker-build.yml}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# the loop: from the comment above it to the "done" that ends it, without the
# YAML's indentation and with the two workflow expressions it prints
awk '/^          # A build that never started is not a build attempt/{on=1} on{print} on && /^          done$/{exit}' "$yml" \
    | sed 's/^          //' | sed 's/\${{ inputs.platform }}/test-platform/; s/\${{ inputs.dockerfile }}/test.dockerfile/' >"$work/loop.sh"
grep -q 'MAX_NOT_STARTED=4' "$work/loop.sh" && grep -q '^done$' "$work/loop.sh" || { echo "could not cut the loop out of $yml"; exit 1; }

fails=0
# case <name> <expected exit> <expected builds> <expected sleeps> <plan...>
# a plan entry is what one docker build does: ok, nostart, late (the same error after real output), other
case_() {
    local name="$1" want_exit="$2" want_builds="$3" want_sleeps="$4" got_exit builds sleeps
    shift 4
    printf '%s\n' "$@" >"$work/plan"
    : >"$work/calls"; : >"$work/sleeps"
    (
        cd "$work"
        docker() {
            if [ "$1 $2" != "buildx build" ]; then return 0; fi      # docker info, container prune, system df
            local n what
            n=$(($(wc -l <"$work/calls") + 1)); echo build >>"$work/calls"
            what="$(sed -n "${n}p" "$work/plan")"
            case "$what" in
            ok)      echo "#1 building"; return 0 ;;
            nostart) echo "ERROR: failed to build: NotFound: forwarding Ping: no such job abc123"; return 1 ;;
            late)    for i in 1 2 3 4 5 6; do echo "#$i step"; done; echo "ERROR: failed to build: NotFound: forwarding Ping: no such job abc123"; return 1 ;;
            *)       echo "#1 building"; echo "ERROR: failed to solve: exit code 1"; return 1 ;;
            esac
        }
        sleep() { echo "$1" >>"$work/sleeps"; }
        BUILD_ARGS="--file test.dockerfile ."
        BUILD_LOG="$(mktemp)"
        set -e
        source "$work/loop.sh"
    ) >"$work/out" 2>&1
    got_exit=$?
    builds=$(wc -l <"$work/calls" | tr -d ' ')
    sleeps="$(tr '\n' ' ' <"$work/sleeps" | sed 's/ $//')"
    if [ "$got_exit" = "$want_exit" ] && [ "$builds" = "$want_builds" ] && [ "$sleeps" = "$want_sleeps" ]; then
        echo "ok    $name"
    else
        echo "FAIL  $name"
        echo "      exit $got_exit (expected $want_exit), $builds builds (expected $want_builds), sleeps '$sleeps' (expected '$want_sleeps')"
        tail -n 6 "$work/out" | sed 's/^/      | /'
        fails=$((fails + 1))
    fi
}

case_ "a build that works is one build"                                  0 1 ""                  ok
case_ "a build that does not start twice and then works"                 0 3 "60 120"            nostart nostart ok
case_ "what happened on 2026-12-09: two failed starts no longer fail the job" 0 3 "60 120"       nostart nostart ok
case_ "four failed starts and then a build that works"                   0 5 "60 120 180 240"    nostart nostart nostart nostart ok
case_ "a build that never starts fails after 4 more starts and 2 attempts" 1 6 "60 120 180 240 30" nostart nostart nostart nostart nostart nostart
case_ "a real failure is a build attempt: two builds, 30 s between"      1 2 "30"                other other
case_ "a real failure and then a build that works"                       0 2 "30"                other ok
case_ "the same error after real output is a build attempt, not a free start" 1 2 "30"           late late
case_ "a failed start, a real failure, then a build that works"          0 3 "60 30"             nostart other ok

# ---------------------------------------------------------------------------
# The push, which comes after the loop and is not part of the build: a push
# that fails is pushed again and nothing is built again. Before, the build
# command pushed too, and a push that failed cost a whole second build.
awk '/^          # The push is not part of the build/{on=1} on{print} on && /^          # end of the push$/{exit}' "$yml" \
    | sed 's/^          //' | sed 's/\${{ inputs.platform }}/test-platform/; s/\${{ inputs.dockerfile }}/test.dockerfile/; s/\${{ github.sha }}/abc123/' >"$work/push.sh"
grep -q 'MAX_PUSH_ATTEMPTS=8' "$work/push.sh" && grep -q '^# end of the push$' "$work/push.sh" || { echo "could not cut the push out of $yml"; exit 1; }
if grep -v '^ *#' "$yml" | grep -q -- '--push'; then
    echo "FAIL  the build command does not push"
    echo "      a --push is back in $yml: a failed push would be a failed build again"
    fails=$((fails + 1))
else
    echo "ok    the build command does not push"
fi

# push_case <name> <expected exit> <expected pushes> <expected sleeps> <image in the store: yes|no> <plan...>
# a plan entry is what one docker push does: ok or fail
push_case() {
    local name="$1" want_exit="$2" want_pushes="$3" want_sleeps="$4" stored="$5" got_exit pushes sleeps builds
    shift 5
    printf '%s\n' "$@" >"$work/plan"
    : >"$work/calls"; : >"$work/sleeps"; : >"$work/builds"
    (
        cd "$work"
        docker() {
            case "$1 $2" in
            "buildx build") echo build >>"$work/builds"; return 0 ;;
            "image inspect") [ "$stored" = yes ]; return ;;
            esac
            if [ "$1" != push ]; then return 0; fi
            local n
            n=$(($(wc -l <"$work/calls") + 1)); echo "$2" >>"$work/calls"
            if [ "$(sed -n "${n}p" "$work/plan")" = ok ]; then return 0; fi
            echo "Get \"https://registry-1.docker.io/v2/\": net/http: request canceled while waiting for connection"
            return 1
        }
        sleep() { echo "$1" >>"$work/sleeps"; }
        IMAGE="nomercyentertainment/ffmpeg-test-platform"
        set -e
        source "$work/push.sh"
    ) >"$work/out" 2>&1
    got_exit=$?
    pushes=$(wc -l <"$work/calls" | tr -d ' ')
    builds=$(wc -l <"$work/builds" | tr -d ' ')
    sleeps="$(tr '\n' ' ' <"$work/sleeps" | sed 's/ $//')"
    if [ "$got_exit" = "$want_exit" ] && [ "$pushes" = "$want_pushes" ] && [ "$sleeps" = "$want_sleeps" ] && [ "$builds" = 0 ]; then
        echo "ok    $name"
    else
        echo "FAIL  $name"
        echo "      exit $got_exit (expected $want_exit), $pushes pushes (expected $want_pushes), sleeps '$sleeps' (expected '$want_sleeps'), $builds builds (expected 0)"
        tail -n 6 "$work/out" | sed 's/^/      | /'
        fails=$((fails + 1))
    fi
}

push_case "both tags are pushed, once each"                                   0 2  ""                           yes ok ok
push_case "what happened on 2026-12-10: a push that times out is pushed again, nothing is built again" 0 3 "30" yes fail ok ok
push_case "three failed pushes of the first tag, then it works"               0 5  "30 60 120"                 yes fail fail fail ok ok
push_case "the second tag fails twice: the first is not pushed again"         0 4  "30 60"                      yes ok fail fail ok
push_case "the waits stop growing at 600 s, and the eighth try can still work" 0 9 "30 60 120 240 480 600 600"  yes fail fail fail fail fail fail fail ok ok
push_case "eight failed pushes fail the job, without a build"                 1 8  "30 60 120 240 480 600 600"  yes fail fail fail fail fail fail fail fail
push_case "an image that is not in the store fails at once, without a push"   1 0  ""                           no  ok ok
# the two tags, in the order the workflow names them: read from the calls of
# one more run of the first case
push_case "the two tags are pushed again in a fresh run" 0 2 "" yes ok ok
if [ "$(tr '\n' ' ' <"$work/calls")" = "nomercyentertainment/ffmpeg-test-platform:latest nomercyentertainment/ffmpeg-test-platform:abc123 " ]; then
    echo "ok    latest first, then the commit's tag"
else
    echo "FAIL  latest first, then the commit's tag"
    echo "      pushed: $(tr '\n' ' ' <"$work/calls")"
    fails=$((fails + 1))
fi

echo
if [ "$fails" -eq 0 ]; then echo "the retry loop: all passed"; else echo "the retry loop: $fails failed"; fi
exit "$((fails > 0))"
