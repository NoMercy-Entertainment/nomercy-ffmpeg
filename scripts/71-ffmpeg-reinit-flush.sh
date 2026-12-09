#!/bin/bash

# The ffmpeg tool lost frames when a stream changed halfway (issue #150).
#
# When a video changes size, or audio changes layout or sample rate, the tool
# builds the filtergraph anew. It freed the old graph without telling it that
# its input had ended, so a filter that is a frame behind lost what it held:
# a deinterlacer that waits for the next picture, the upscale filter with a
# video model, the last samples of a resampler. One frame at every change,
# filled at a constant frame rate with a copy of its neighbour.
#
# scripts/includes/ffmpeg-reinit-flush.patch ends the old graph first and
# passes on what it was holding. It is our own patch, not an upstream one:
# FFmpeg master has the same loss (code.ffmpeg.org issues #20981, #24690 and
# #25314, open on 2026-12-09). The patch file says under which conditions a
# frame is passed on; in every other case the output is what it was before.
# NOMERCY_REINIT_FLUSH=0 in the environment switches it off at run time.
#
# It changes fftools/ffmpeg_filter.c only, which no other script here touches.
# tests/reinit-flush.test.sh tests the result.
#
# Two texts of the patch are read by a test outside this repository, the
# upscale filter's own suite (its test of a video that changes size, with the
# video model): the words "the previous filter graph was holding" in the
# binary say that the patch is there, and at -v verbose the line "Sending 1
# frame(s) the previous filter graph was holding" is asked for. Rewording
# that log line leaves that test out or fails it.
#
# The patch has a marker line. An FFmpeg that already has the line is left
# alone. A patch that no longer applies stops the build: building without it
# in silence would bring the lost frames back unnoticed.

FF="/build/ffmpeg"
PATCH="/scripts/includes/ffmpeg-reinit-flush.patch"
TARGET="${FF}/fftools/ffmpeg_filter.c"
# the call that ends the old graph, where the tool rebuilds the filtergraph
MARKER="flush_old_graph(fg, fgt, ifilter, frame, tmp);"

if [ ! -f "${PATCH}" ]; then
    log "  ERROR: ${PATCH} not found"
    exit 1
fi
if [ ! -f "${TARGET}" ]; then
    log "  ERROR: ${TARGET} not found"
    exit 1
fi

if grep -qF -- "${MARKER}" "${TARGET}"; then
    log "  ffmpeg-reinit-flush.patch: fftools/ffmpeg_filter.c already has it, skipping"
    exit 0
fi

patch -d "${FF}" -p1 --fuzz=0 --forward <"${PATCH}" 2>&1 | log -a
if [ "${PIPESTATUS[0]}" -ne 0 ]; then
    log "  ERROR: ffmpeg-reinit-flush.patch does not apply to FFmpeg ${ffmpeg_source_version:-${ffmpeg_version}}"
    log "         rebase scripts/includes/ffmpeg-reinit-flush.patch, or drop it if FFmpeg now ends the old graph itself"
    exit 1
fi
if ! grep -qF -- "${MARKER}" "${TARGET}"; then
    log "  ERROR: ffmpeg-reinit-flush.patch applied, but fftools/ffmpeg_filter.c does not have the fix"
    exit 1
fi
log "  Applied ffmpeg-reinit-flush.patch"

exit 0
