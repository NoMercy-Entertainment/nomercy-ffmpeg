#!/bin/bash

# Fixes FFmpeg has upstream that the release this build uses does not carry.
# All are applied unchanged. Four groups:
#
# 1. Security fixes on master that were not picked into release/9.1 before
#    the tag (FFmpeg 9.1 fixes 121 of the 125 CVEs that were open against
#    9.0.2; these are two of the remaining fixes):
#
#   60bc31fcf654  avcodec/jpeglsdec: decode line interleaved scans with more
#                 than 8 bits                                (CVE-2026-125243)
#   b8f159858e2f  libavcodec/v4l2_buffers: fixing buffer alignment issue
#                                       (CVE-2026-125208, CVE-2026-125270)
#
# 2. The fixes FFmpeg's release/9.1 branch has gained since the n9.1 tag
#    (they will be 9.1.1), as far as they are in code this build compiles:
#
#   b2efecd       avformat/cafdec: reject out of range priming and remainder
#                 frames
#   19aaa5e       avformat/http: treat unknown-length clean EOF as EOF, not
#                 EIO
#   b19b76d       avcodec/libx265: set has_b_frames
#   c74d46f       avcodec/cbs_lcevc: fix parsing encoded data blocks with no
#                 residuals (the lcevc_metadata bitstream filter uses it)
#   88863b6       avformat/cafdec: fix CBR packet tables before the data
#                 chunk (also an overflow check on the packet count)
#   d2bd70b       avformat/cafdec: skip chunks before data on non-seekable
#                 input
#   918444b       avutil/eval: apply the sign to root, taylor, while, random
#                 and randomi
#   2df6dab       avcodec/hevc: drop the pending output frames when flushing
#   79619c5       avcodec/nvenc: treat a GOP size of 1 as intra-only
#
#    Not taken from that branch: the two lcevcdec commits (liblcevc-dec is
#    not enabled on any platform) and the configure change for libmp3lame.
#
# 3. Fixes that are in FFmpeg 9.0.3 (2026-11-28) and not in 9.1 or on
#    release/9.1: 9.0.3 took them from master after 9.1 was branched. Found
#    on 2026-12-07 by comparing the 1004 commits of 9.0.3 with release/9.1;
#    these are the ones in code this build compiles (the three libaribcaption
#    commits are not):
#
#   5d04db5       avcodec/v210dec: keep SIMD stores within the decoded row
#                 (an out-of-bounds write on AVX-512 CPUs)
#   b21727a       avcodec/opus/rc: avoid a 32-bit shift when flushing raw
#                 bits
#   e3f2e92       avcodec/cavsdec: clear the residual after a failed dequant
#   72833c7       avcodec/cavsdec: check decode_pic() return value
#   94110fb       avformat/oggparsevorbis: fix chained streams with headers
#                 over 64 KiB
#   4a598d8       avcodec/hevc: initialize inverse quantization tables
#                 through QP 75 (9.0.3's own form; c11f95d on master)
#   35ce570       avcodec/dxva2: limit the surface pool to 127 surfaces
#   c422dfd       avcodec/vulkan_encode_av1: use PRIMARY_REF_NONE for key
#                 frames
#   8db0d5b       avcodec/vulkan_encode_av1: name the second P reference
#                 consistently
#   ea624d1       avcodec/vulkan_encode_av1: zero constantQIndex when rate
#                 control is on
#   b9fada3       avformat/dashdec: compute segment bounds after refreshing
#                 manifest
#   44178a5       avformat/dashdec: keep timeline position in ticks on
#                 manifest refresh
#   0e164cf       avformat/dashdec: pace fragment-open retries to avoid
#                 exhausting max reloads on live content
#
# 4. One build fix: FFmpeg 9.1 does not compile against Vulkan-Headers
#    1.4.370, which this build has (ffmpeg-base.dockerfile):
#
#   8538c65       avutil/hwcontext_vulkan: fix build with Vulkan-Headers
#                 1.4.370
#
# The order below matters where two patches change one file: each is the
# upstream commit as it applies on top of the ones before it.
#
# Each fix has a marker line. A release that already carries the fix is left
# alone, and the patch file says when it can go. A fix that no longer applies
# stops the build: silently building without it is the one outcome this
# script exists to prevent.

FF="/build/ffmpeg"
PATCH_DIR="/scripts/includes"

# backport <patch file> <file it changes> <line only the fixed file has>
backport() {
    local patch="${PATCH_DIR}/$1" target="${FF}/$2" marker="$3"

    if [ ! -f "${patch}" ]; then
        log "  ERROR: ${patch} not found"
        exit 1
    fi
    if [ ! -f "${target}" ]; then
        log "  ERROR: ${target} not found"
        exit 1
    fi
    if grep -qF -- "${marker}" "${target}"; then
        log "  $1: FFmpeg ${ffmpeg_source_version:-${ffmpeg_version}} already carries this fix, skipping (the patch file can go)"
        return 0
    fi
    patch -d "${FF}" -p1 --fuzz=0 --forward <"${patch}" 2>&1 | log -a
    if [ "${PIPESTATUS[0]}" -ne 0 ]; then
        log "  ERROR: $1 does not apply to FFmpeg ${ffmpeg_source_version:-${ffmpeg_version}}"
        exit 1
    fi
    if ! grep -qF -- "${marker}" "${target}"; then
        log "  ERROR: $1 applied, but $2 does not have the fix"
        exit 1
    fi
    log "  Applied $1"
}

backport ffmpeg-jpegls-16bit-line-interleaved.patch libavcodec/jpeglsdec.c \
    "only single component scans can have more than 8 bits"
backport ffmpeg-v4l2-buffer-alignment.patch libavcodec/v4l2_buffers.c \
    "v4l2_buffer_swframe_to_single_buffer"
backport ffmpeg-cafdec-priming-remainder.patch libavformat/cafdec.c \
    "priming > INT32_MAX || caf->remainder > INT32_MAX"
backport ffmpeg-http-unknown-length-eof.patch libavformat/http.c \
    "The peer closed before the next chunk header."
backport ffmpeg-libx265-has-b-frames.patch libavcodec/libx265.c \
    "x265 may adjust the B-frame settings when opening the encoder"
backport ffmpeg-vulkan-headers-1-4-370.patch libavutil/hwcontext_vulkan.c \
    "* portability implementations still expose it and require it enabled */"
backport ffmpeg-cbs-lcevc-no-residuals.patch libavcodec/cbs_lcevc_syntax_template.c \
    "// The process block is size-delimited and may contain only chunk flags,"
backport ffmpeg-cafdec-cbr-packet-table.patch libavformat/cafdec.c \
    "if (num_packets > INT64_MAX / FFMAX(caf->bytes_per_packet,"
backport ffmpeg-cafdec-nonseekable-chunks.patch libavformat/cafdec.c \
    "/* skip the rest of the chunk, without skipping data on pipes */"
backport ffmpeg-eval-sign.patch libavutil/eval.c \
    "return e->value * (min + (max - min) * r / UINT64_MAX);"
backport ffmpeg-hevc-flush-output.patch libavcodec/hevc/hevcdec.c \
    "av_container_fifo_drain(s->output_fifo, av_container_fifo_can_read(s->output_fifo));"
backport ffmpeg-nvenc-gop-1.patch libavcodec/nvenc.c \
    "} else if (avctx->gop_size >= 0) {"
backport ffmpeg-v210dec-simd-row-bounds.patch libavcodec/v210dec.c \
    "* samples (4 chroma samples). Leave room for those stores within the row. */"
backport ffmpeg-opus-rc-raw-bits-shift.patch libavcodec/opus/rc.c \
    "rc->rb.cacheval |= (to_write < 32 ? av_zero_extend(val, to_write) : val) << rc->rb.cachelen;"
backport ffmpeg-cavsdec-residual-after-error.patch libavcodec/cavsdec.c \
    "/* dequant() can write before it fails, so always clear the block */"
backport ffmpeg-cavsdec-decode-pic-return.patch libavcodec/cavsdec.c \
    "ret = decode_pic(h);"
backport ffmpeg-oggvorbis-chained-headers.patch libavformat/oggparsevorbis.c \
    "uint64_t total_size = (uint64_t)priv->header_size + priv->comment_size +"
backport ffmpeg-hevc-dequant-qp75.patch libavcodec/hevc/cabac.c \
    "10, 10, 11, 11, 11, 11, 11, 11, 12, 12, 12, 12"
backport ffmpeg-dxva2-surface-pool.patch libavcodec/dxva2.c \
    "* reserve 127 as the invalid index. The AV1 specification uses 8 bits with 255"
backport ffmpeg-vulkan-av1-key-frame-ref.patch libavcodec/vulkan_encode_av1.c \
    "ap->av1pic_info.primary_ref_frame = STD_VIDEO_AV1_PRIMARY_REF_NONE;"
backport ffmpeg-vulkan-av1-second-p-ref.patch libavcodec/vulkan_encode_av1.c \
    "name = set_name_slot(ap_ref->av1pic_info.current_frame_id, name_slots, ref_name_mask, 0);"
backport ffmpeg-vulkan-av1-constant-qindex.patch libavcodec/vulkan_encode_av1.c \
    "/* With rate control on, the driver picks the quantiser; constantQIndex must be 0"
backport ffmpeg-dashdec-segment-bounds.patch libavformat/dashdec.c \
    "if (pls->cur_seq_no < min_seq_no) {"
backport ffmpeg-dashdec-timeline-ticks.patch libavformat/dashdec.c \
    "int64_t currentTime = get_segment_start_time_based_on_timeline(cur_video, cur_video->cur_seq_no);"
backport ffmpeg-dashdec-open-retries.patch libavformat/dashdec.c \
    "* can_refresh/minimum_update_period: manifest is dynamic and still updating"

exit 0
