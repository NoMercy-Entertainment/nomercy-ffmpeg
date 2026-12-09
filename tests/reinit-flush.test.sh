#!/bin/bash
# What the ffmpeg tool does with the frames a filter still holds when a change
# in the stream (another picture size, another audio layout or rate) makes it
# build the filtergraph anew. Issue #150: it freed the old graph without ending
# it, so a filter that is one frame behind lost a frame at every change.
# scripts/includes/ffmpeg-reinit-flush.patch ends the old graph first.
#
#   tests/reinit-flush.test.sh <ffmpeg> [<ffmpeg without the patch>]
#
# One line per check, exit 1 if any failed. Two kinds of check:
#
#   "kept"       a holding filter across a change gives out every frame.
#                These fail on an ffmpeg without the patch.
#   "as before"  a command the patch must not change gives the output it gave
#                before: graphs that never end by themselves (apad, tpad, loop),
#                padding and tails, filters that hold nothing, streams without a
#                change, -reinit_filter 0. The output is compared with that of
#                the ffmpeg without the patch. When none is given, with that of
#                <ffmpeg> itself run with NOMERCY_REINIT_FLUSH=0, the switch
#                that turns the patch's work off.
#
# Everything is made here from lavfi sources; nothing is downloaded.

ff="$1"
old="${2:-}"
if [ -z "$ff" ] || ! "$ff" -version >/dev/null 2>&1; then
    echo "usage: $0 <ffmpeg> [<ffmpeg without the patch>]"
    exit 2
fi
abs() { case "$1" in /* | ?:[\\/]*) echo "$1" ;; */*) echo "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")" ;; *) command -v "$1" ;; esac; }
ff="$(abs "$ff")"
[ -n "$old" ] && old="$(abs "$old")"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work" || exit 2   # relative names from here on: they mean the same to a Windows ffmpeg.exe

limit=""
command -v timeout >/dev/null 2>&1 && limit="timeout 120"

fails=0
ok() { echo "ok    $1"; }
bad() {
    echo "FAIL  $1"
    shift
    for line in "$@"; do echo "      $line"; done
    fails=$((fails + 1))
}

# crc <binary> <out> <ffmpeg arguments...>: the run's framecrc in <out>, its
# messages in <out>.log; the exit code is ffmpeg's (124: it did not end)
crc() {
    local bin="$1" out="$2"
    shift 2
    $limit "$bin" -nostdin -y -v error "$@" -f framecrc "$out" 2>"$out.log"
}
# the reference for an "as before" check
crc_before() {
    local out="$1"
    shift
    if [ -n "$old" ]; then
        crc "$old" "$out" "$@"
    else
        NOMERCY_REINIT_FLUSH=0 crc "$ff" "$out" "$@"
    fi
}
col() { tr -d ' \r' <"$2" | awk -F, -v c="$1" '!/^#/ { print $c }'; }   # column <n> of a framecrc file
sums() { col 6 "$1"; }
times() { col 3 "$1"; }
samples() { tr -d ' \r' <"$1" | awk -F, '!/^#/ { n += $4 } END { print n + 0 }'; }
rising() { awk 'NR > 1 && $1 <= prev { bad = 1 } { prev = $1 } END { exit bad }'; }
# level <file> <from> <to>: the mean volume of that stretch of its audio, in whole dB (silence is -91)
level() {
    "$ff" -nostdin -hide_banner -i "$1" -map 0:a -af "atrim=start=$2:end=$3,volumedetect" -f null - 2>&1 \
        | sed -n 's/.*mean_volume: \(-\{0,1\}[0-9]*\).*/\1/p' | tail -n 1
}

# ---------------------------------------------------------------------------
# What the tests read
# ---------------------------------------------------------------------------
# Pictures: six of 64x48, then five of 46x30. One per second of testsrc2, so
# no two are alike and a copy of a neighbour shows in the checksums.
"$ff" -nostdin -v error -f lavfi -i testsrc2=s=64x48:r=1 -frames:v 11 -pix_fmt gray -start_number 0 a%d.pgm
"$ff" -nostdin -v error -f lavfi -i testsrc2=s=46x30:r=1 -frames:v 11 -pix_fmt gray -start_number 0 b%d.pgm
# row <name> <sizes>: a row of pictures <name>/f0.pgm ..., one per letter of
# <sizes> (a: 64x48, b: 46x30), and each stretch of one size again on its own
# in <name>.1, <name>.2, ... with the numbers it has in the row.
row() {
    local name="$1" sizes="$2" i=0 part=0 size last=""
    mkdir "$name"
    while [ "$i" -lt "${#sizes}" ]; do
        size="${sizes:$i:1}"
        if [ "$size" != "$last" ]; then
            part=$((part + 1))
            mkdir "$name.$part"
            last="$size"
        fi
        cp "$size$i.pgm" "$name/f$i.pgm" && cp "$size$i.pgm" "$name.$part/f$i.pgm"
        i=$((i + 1))
    done
}
row both aaaaaabbbbb    # the change in the middle
row three aaaabbbaaaa   # two changes
row early abbbb         # the change at the second picture: nothing is out yet
row late aaaaab         # the change at the last picture
PICS="-framerate 25 -start_number 0 -i both/f%d.pgm"
PICS_SAME="-framerate 25 -start_number 0 -i a%d.pgm"

# An encoded stream that changes size: MPEG-2 in MPEG-TS, 12 frames of 64x48
# and 10 of 96x64, one file after the other.
"$ff" -nostdin -v error -f lavfi -i testsrc2=s=64x48:r=25 -frames:v 12 -c:v mpeg2video -g 1 -q:v 2 -f mpegts v1.ts
"$ff" -nostdin -v error -f lavfi -i testsrc2=s=96x64:r=25 -frames:v 10 -c:v mpeg2video -g 1 -q:v 2 -f mpegts v2.ts
cat v1.ts v2.ts >video.ts

# Audio that changes: MP2, a second of 440 Hz in stereo, then a second of
# 880 Hz in mono (changes.mp2) or at 48 kHz (rate.mp2).
"$ff" -nostdin -v error -f lavfi -i sine=f=440:r=44100:d=1 -ac 2 -c:a mp2 -f mp2 s1.mp2
"$ff" -nostdin -v error -f lavfi -i sine=f=880:r=44100:d=1 -ac 1 -c:a mp2 -f mp2 s2.mp2
"$ff" -nostdin -v error -f lavfi -i sine=f=880:r=48000:d=1 -ac 2 -c:a mp2 -f mp2 s3.mp2
cat s1.mp2 s2.mp2 >changes.mp2
cat s1.mp2 s3.mp2 >rate.mp2

for f in both/f10.pgm video.ts changes.mp2 rate.mp2; do
    if [ ! -s "$f" ]; then
        echo "FAIL  could not make the test input $f with $ff"
        exit 1
    fi
done

echo "ffmpeg:    $ff"
if [ -n "$old" ]; then
    echo "as before: compared with $old"
else
    echo "as before: compared with the same ffmpeg under NOMERCY_REINIT_FLUSH=0 (no ffmpeg without the patch given)"
fi
echo

# ---------------------------------------------------------------------------
# Kept: a filter that holds frames gives out every frame across a change
# ---------------------------------------------------------------------------

# kept_pictures <name> <row> <filter> [<output options>]: the row, with its
# changes of size, through <filter> gives frame for frame what its stretches
# of one size give when each is filtered alone; nothing twice, nothing
# missing, in order.
kept_pictures() {
    local name="$1" pics="$2" filter="$3" n part first
    shift 3
    crc "$ff" whole.crc -framerate 25 -start_number 0 -i "$pics/f%d.pgm" -vf "$filter,scale=64:48" "$@" \
        || { bad "$name" "ffmpeg failed: $(head -n 1 whole.crc.log)"; return; }
    : >want.txt
    for part in "$pics".[0-9]; do
        first=$(ls "$part" | tr -dc '0-9\n' | sort -n | head -n 1)
        crc "$ff" part.crc -framerate 25 -start_number "$first" -i "$part/f%d.pgm" -vf "$filter,scale=64:48" \
            || { bad "$name" "ffmpeg failed on $part alone: $(head -n 1 part.crc.log)"; return; }
        sums part.crc >>want.txt
    done
    sums whole.crc >got.txt
    n=$(wc -l <want.txt | tr -d ' ')
    if [ "$n" -lt "$(ls "$pics" | wc -l)" ] || [ "$(sort -u want.txt | wc -l | tr -d ' ')" != "$n" ]; then
        bad "$name" "the test is broken: the $n frames it compares with are too few or not all different"
    elif ! cmp -s want.txt got.txt; then
        bad "$name" "frames out: $(wc -l <got.txt | tr -d ' '), expected $n; checksums (expected | got):" \
            "$(paste -d'|' want.txt got.txt | tr '\n' ' ')"
    elif ! times whole.crc | rising; then
        bad "$name" "the timestamps do not rise: $(times whole.crc | tr '\n' ' ')"
    else
        ok "$name ($n frames)"
    fi
}

kept_pictures "kept: pictures that change size through yadif, a filter one frame behind" both yadif
kept_pictures "kept: the same at a constant frame rate, where the lost frame showed as a duplicate" both yadif -fps_mode cfr
kept_pictures "kept: yadif, two changes of size" three yadif
kept_pictures "kept: yadif, the change at the second picture" early yadif
kept_pictures "kept: yadif, the change at the last picture" late yadif
kept_pictures "kept: yadif at field rate, two frames out for one in" both yadif=1
kept_pictures "kept: bwdif" both bwdif=0
kept_pictures "kept: reverse, which holds every frame until the end" both reverse

name="kept: MPEG-2 that changes size through yadif gives as many frames as the decoder gave"
if crc "$ff" ts_yadif.crc -i video.ts -vf yadif,scale=64:48 && crc "$ff" ts_plain.crc -i video.ts -vf scale=64:48; then
    if [ "$(times ts_yadif.crc)" = "$(times ts_plain.crc)" ] && [ "$(times ts_plain.crc | wc -l)" -ge 20 ]; then
        ok "$name ($(times ts_yadif.crc | wc -l | tr -d ' ') frames)"
    else
        bad "$name" "frames through yadif: $(times ts_yadif.crc | wc -l | tr -d ' '), frames decoded: $(times ts_plain.crc | wc -l | tr -d ' ')"
    fi
else
    bad "$name" "ffmpeg failed: $(head -n 1 ts_yadif.crc.log ts_plain.crc.log 2>/dev/null | tr '\n' ' ')"
fi

name="kept: a video chain and an audio chain in one filter_complex, the video changes size"
if crc "$ff" av.crc $PICS -i changes.mp2 -filter_complex "[0:v]yadif,scale=64:48[v];[1:a]anull[a]" -map "[v]" -map "[a]" -map_metadata -1 \
    && crc "$ff" part1.crc -framerate 25 -start_number 0 -i both.1/f%d.pgm -vf yadif,scale=64:48 \
    && crc "$ff" part2.crc -framerate 25 -start_number 6 -i both.2/f%d.pgm -vf yadif,scale=64:48; then
    { sums part1.crc; sums part2.crc; } >want.txt
    tr -d ' \r' <av.crc | awk -F, '!/^#/ && $1 == 0 { print $6 }' >got.txt
    if cmp -s want.txt got.txt; then ok "$name"; else
        bad "$name" "video frames out: $(wc -l <got.txt | tr -d ' '), expected $(wc -l <want.txt | tr -d ' ')"
    fi
else
    bad "$name" "ffmpeg failed: $(head -n 1 av.crc.log)"
fi

# Audio. Each second alone gives a count of samples; the two in one stream
# must give the sum. Without the patch the resampler's last samples of the
# first second are lost, and areverse loses the whole first second.
kept_audio() {
    local name="$1" want got
    shift
    if crc "$ff" whole.crc -i changes.mp2 "$@" && crc "$ff" part1.crc -i s1.mp2 "$@" && crc "$ff" part2.crc -i s2.mp2 "$@" -ac 2; then
        want=$(($(samples part1.crc) + $(samples part2.crc)))
        got=$(samples whole.crc)
        if [ "$got" = "$want" ] && [ "$want" -gt 40000 ]; then ok "$name ($got samples)"; else
            bad "$name" "samples out: $got, expected $want ($(samples part1.crc) + $(samples part2.crc))"
        fi
    else
        bad "$name" "ffmpeg failed: $(head -n 1 whole.crc.log part1.crc.log part2.crc.log 2>/dev/null | tr '\n' ' ')"
    fi
}
kept_audio "kept: audio that changes layout while it is resampled keeps the resampler's last samples" -ar 22050
kept_audio "kept: audio that changes layout through areverse, which holds everything" -af areverse

# ---------------------------------------------------------------------------
# As before: what the patch must not change
# ---------------------------------------------------------------------------

# as_before <name> <ffmpeg arguments...>: the run ends without an error and
# its output is, byte for byte, that of the reference.
as_before() {
    local name="$1" code
    shift
    crc "$ff" new.crc "$@"
    code=$?
    if [ "$code" = 124 ]; then
        bad "$name" "the run did not end within 120 seconds"
    elif [ "$code" != 0 ]; then
        bad "$name" "ffmpeg failed with exit code $code: $(head -n 1 new.crc.log)"
    elif ! crc_before before.crc "$@"; then
        bad "$name" "the reference run failed: $(head -n 1 before.crc.log)"
    elif ! grep -qv '^#' new.crc; then
        bad "$name" "the run gave no frames at all"
    elif cmp -s before.crc new.crc; then
        ok "$name ($(grep -vc '^#' new.crc) frames)"
    else
        bad "$name" "the output differs from before; first differences (< before, > now):" \
            "$(diff before.crc new.crc | grep '^[<>]' | head -n 6 | tr '\n' ' ')"
    fi
}

# graphs that never end once their input has: the run must end, with the
# real frames after the change and not padding in their place
as_before "as before: tpad=stop=-1 across a size change, -frames:v 30" $PICS -vf tpad=stop=-1,scale=64:48 -frames:v 30
as_before "as before: tpad=stop=-1 across a size change, -t 2" $PICS -vf tpad=stop=-1,scale=64:48 -t 2
as_before "as before: tpad=stop=-1:stop_mode=clone" $PICS -vf tpad=stop=-1:stop_mode=clone,scale=64:48 -frames:v 30
as_before "as before: loop=-1 across a size change" $PICS -vf loop=loop=-1:size=3,scale=64:48 -frames:v 30
as_before "as before: yadif before endless padding (the held frame stays lost)" $PICS -vf yadif,tpad=stop=-1,scale=64:48 -frames:v 30
as_before "as before: tpad=stop=-1 on MPEG-2 that changes size" -i video.ts -vf tpad=stop=-1,scale=64:48 -frames:v 40
as_before "as before: apad across an audio change, -t 3" -i changes.mp2 -af apad -t 3
as_before "as before: apad across a rate change while resampling, -t 3" -i rate.mp2 -af apad -ar 22050 -t 3
as_before "as before: aloop=-1 across an audio change, -t 3" -i changes.mp2 -af aloop=loop=-1:size=4410 -t 3

# padding and tails that do end, and timestamps a filter moves or restarts
as_before "as before: tpad=stop_duration=1, padding that ends" $PICS -vf tpad=stop_duration=1,scale=64:48
as_before "as before: timestamps halved, then endless padding" $PICS -vf "setpts=0.5*PTS,tpad=stop=-1,scale=64:48" -frames:v 30
as_before "as before: timestamps halved, then two frames of padding" $PICS -vf "setpts=0.5*PTS,tpad=stop_duration=0.08,scale=64:48"
as_before "as before: timestamps moved back, then endless padding" $PICS -vf "setpts=PTS-0.12/TB,tpad=stop=-1,scale=64:48" -frames:v 30
as_before "as before: setpts=PTS-STARTPTS before yadif (the new graph starts at 0 again)" $PICS -vf "setpts=PTS-STARTPTS,yadif,scale=64:48"
as_before "as before: loop=2, a loop that ends" $PICS -vf loop=loop=2:size=3,scale=64:48
as_before "as before: apad=pad_dur=1" -i changes.mp2 -af apad=pad_dur=1
as_before "as before: aecho, a tail after the end" -i changes.mp2 -af aecho=0.8:0.9:500:0.5
as_before "as before: atempo=2 before apad" -i changes.mp2 -af atempo=2,apad -t 3
as_before "as before: a hole in the audio before apad" -i changes.mp2 -af "aselect='not(between(t\,0.8\,1.2))',apad" -t 3
as_before "as before: showwavespic, one picture at the end" -i changes.mp2 -filter_complex "[0:a]showwavespic=s=64x32"
as_before "as before: showwavespic with -frames:v 1" -i changes.mp2 -filter_complex "[0:a]showwavespic=s=64x32" -frames:v 1

# filters that hold nothing
as_before "as before: null across a size change" $PICS -vf null
as_before "as before: scale across a size change" $PICS -vf scale=64:48
as_before "as before: no filter at all across a size change" $PICS
as_before "as before: scale on MPEG-2 that changes size" -i video.ts -vf scale=64:48
as_before "as before: anull across an audio change" -i changes.mp2 -af anull
as_before "as before: no filter at all across an audio change" -i changes.mp2

# an output that is finished before the change
as_before "as before: -frames:v 3, done before the change" $PICS -vf yadif,scale=64:48 -frames:v 3
as_before "as before: -t 0.16, done before the change" $PICS -vf yadif,scale=64:48 -t 0.16

# -reinit_filter 0: the graph is kept, nothing is rebuilt
as_before "as before: -reinit_filter 0" -reinit_filter 0 $PICS -vf scale=64:48,yadif

# no change in the stream at all
as_before "as before: no change, video and audio encoded (yadif, aresample)" \
    -f lavfi -i testsrc2=s=64x48:r=25:d=1 -f lavfi -i sine=d=1 -vf yadif -af aresample=22050 -c:v mpeg2video -c:a mp2 -bitexact
as_before "as before: no change, pictures through yadif" $PICS_SAME -vf yadif
as_before "as before: no change, a filter_complex with two inputs (overlay)" \
    -f lavfi -i testsrc2=s=64x48:r=25:d=1 -f lavfi -i color=red:s=16x16:r=25:d=1 -filter_complex overlay
as_before "as before: no change, audio through apad, -t 2" -f lavfi -i sine=d=1 -af apad -t 2

# apad with -shortest across an audio change. How much padding -shortest lets
# through differs from run to run, with and without the patch, so this is not
# compared byte for byte: the run must end, the second after the change must
# be the 880 Hz that is in the file and not silence, and what follows the
# file's two seconds must be padding.
name="as before: apad and -shortest across an audio change ends, with the real audio after the change"
$limit "$ff" -nostdin -v error -f lavfi -i color=s=32x32:r=25:d=3 -i changes.mp2 -af apad -shortest \
    -c:v mpeg2video -c:a pcm_s16le -y shortest.nut 2>shortest.log
code=$?
after=$(level shortest.nut 1.3 1.9)
padded=$(level shortest.nut 2.3 2.9)
if [ "$code" = 124 ]; then
    bad "$name" "the run did not end within 120 seconds"
elif [ "$code" != 0 ]; then
    bad "$name" "ffmpeg failed with exit code $code: $(head -n 1 shortest.log)"
elif [ -z "$after" ] || [ "$after" -lt -40 ]; then
    bad "$name" "mean volume 1.3-1.9 s is '${after}' dB: the audio after the change is not there"
elif [ -z "$padded" ] || [ "$padded" -gt -80 ]; then
    bad "$name" "mean volume 2.3-2.9 s is '${padded}' dB: expected the silence of apad"
else
    ok "$name (after the change ${after} dB, padding ${padded} dB)"
fi

name="as before: apad and -t 3 across an audio change has the real audio after the change"
$limit "$ff" -nostdin -v error -i changes.mp2 -af apad -t 3 -c:a pcm_s16le -y padded.wav 2>padded.log
code=$?
after=$(level padded.wav 1.3 1.9)
padded=$(level padded.wav 2.3 2.9)
if [ "$code" != 0 ]; then
    bad "$name" "ffmpeg exit code $code: $(head -n 1 padded.log)"
elif [ -z "$after" ] || [ "$after" -lt -40 ] || [ -z "$padded" ] || [ "$padded" -gt -80 ]; then
    bad "$name" "mean volume 1.3-1.9 s '${after}' dB (expected the 880 Hz tone), 2.3-2.9 s '${padded}' dB (expected silence)"
else
    ok "$name (after the change ${after} dB, padding ${padded} dB)"
fi

# The switch itself. With an ffmpeg without the patch at hand: switched off,
# the patched ffmpeg loses the frame exactly as that one does.
name="the switch: NOMERCY_REINIT_FLUSH=0 gives what the ffmpeg without the patch gives"
if [ -z "$old" ]; then
    echo "SKIP  $name (needs the ffmpeg without the patch as second argument)"
else
    crc "$old" before.crc $PICS -vf yadif,scale=64:48
    NOMERCY_REINIT_FLUSH=0 crc "$ff" off.crc $PICS -vf yadif,scale=64:48
    crc "$old" before2.crc -i rate.mp2 -ar 22050
    NOMERCY_REINIT_FLUSH=0 crc "$ff" off2.crc -i rate.mp2 -ar 22050
    if cmp -s before.crc off.crc && cmp -s before2.crc off2.crc && grep -qv '^#' off.crc; then ok "$name"; else
        bad "$name" "frames: $(grep -vc '^#' before.crc) without the patch, $(grep -vc '^#' off.crc) switched off"
    fi
fi

echo
if [ "$fails" -eq 0 ]; then echo "reinit flush: all passed"; else echo "reinit flush: $fails failed"; fi
exit "$((fails > 0))"
