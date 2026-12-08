#!/bin/bash

#/******************************/#
#/*  Made by Phillippe Pelzer  */#
#/*  https://github.com/Fill84 */#
#/******************************/#

# The upscale video filter (#107): super-resolution networks on the ggml that
# whisper.cpp already carries (scripts/48-whisper.sh). Its models are the
# GGUF files of NoMercy-Entertainment/nomercy-upscale-models.
#
# The filter comes from its own repository, always at its newest RELEASE --
# the arrangement of 60-stemsplit.sh and 49-beatdetect.sh, and the owner's
# decision of 2026-09-30 for the repositories that are theirs. The two
# consequences written down there hold here too: a build is not reproducible
# from this repository alone, and there is no digest to check against, so the
# content checks below carry that weight, and the tag, the byte count and the
# digest go into the log.
#
# Two files are fetched, not one. install.sh is the filter's own way into an
# FFmpeg source: it looks up the three places the filter is registered in
# before it writes anything, and its repository tests it on a made-up tree.
# Using it keeps one copy of that knowledge, with the filter it belongs to.
#
# Forgejo's API only, by the owner's decision of 2026-12-08: this filter has
# no file in the sources mirror. (Not Forgejo's web route, for the reason
# 60-stemsplit.sh gives.)
upscale_api=https://forgejo.phillippepelzer.me/api/v1/repos/FiLL/ffmpeg-upscale
upscale_dir=/build/upscale
upscale_dst=/build/ffmpeg/libavfilter/vf_upscale.c

rm -f /ffmpeg_build.log
touch /ffmpeg_build.log

# CI resolves the newest tag once per run and passes it in as UPSCALE_TAG, so
# all seven platforms build the same release, and the Dockerfile ARG of that
# name makes a new release rerun init.sh instead of replaying the previous
# download from the build cache. A local build passes nothing and resolves
# the newest release here.
if [ -n "${UPSCALE_TAG}" ]; then
    log "Step 0: Using ffmpeg-upscale ${UPSCALE_TAG}, chosen once for this build run"
    upscale_tag=${UPSCALE_TAG}
else
    log "Step 0: Resolving the newest ffmpeg-upscale release"
    upscale_tag=$(curl -fsSL --retry 3 --max-time 60 "${upscale_api}/releases/latest" 2>/dev/null \
        | sed -n 's/.*"tag_name" *: *"\([^"]*\)".*/\1/p')
fi
if [ -z "${upscale_tag}" ]; then
    log "  ✗ ERROR: could not resolve the newest release from ${upscale_api}/releases/latest"
    log "      (no tag_name in the response -- server unreachable, or no release published yet)"
    exit 1
fi
log "  ✓ building release ${upscale_tag}"

# upscale_fetch <path in the repository> <marker> <marker>: the file as the
# tag has it, into ${upscale_dir}. `curl -f` does not catch an error page
# served with HTTP 200, so a file without both markers is refused.
upscale_fetch() {
    local path="$1" out="${upscale_dir}/$1" url="${upscale_api}/raw/$1?ref=${upscale_tag}"
    mkdir -p "$(dirname "${out}")"
    rm -f "${out}"
    if curl -fsSL --retry 3 --max-time 120 -o "${out}" "${url}" \
        && grep -q -- "$2" "${out}" && grep -q -- "$3" "${out}"; then
        log "  ✓ ${path} fetched from ${url}"
        return 0
    fi
    if [ -s "${out}" ]; then
        log "  ✗ ERROR: ${url} did not serve ${path} ($(wc -c < "${out}") bytes, first line: $(head -1 "${out}" | cut -c1-70))"
    else
        log "  ✗ ERROR: ${url} could not be fetched"
    fi
    rm -f "${out}"
    return 1
}
rm -rf "${upscale_dir}"
upscale_fetch src/vf_upscale.c "ff_vf_upscale" "define UPSCALE_VERSION" || exit 1
upscale_fetch install.sh "upscale_filter_deps" "libavfilter/allfilters.c" || exit 1

upscale_declared=$(sed -n 's/^#define UPSCALE_VERSION *"\([^"]*\)".*/\1/p' "${upscale_dir}/src/vf_upscale.c" | head -1)
upscale_line="vf_upscale.c ${upscale_tag} (declares ${upscale_declared:-?}), $(wc -c < "${upscale_dir}/src/vf_upscale.c") bytes, sha256 $(sha256sum "${upscale_dir}/src/vf_upscale.c" | cut -d' ' -f1)"
log "  ✓ ${upscale_line}"
log "  ✓ install.sh ${upscale_tag}, $(wc -c < "${upscale_dir}/install.sh") bytes, sha256 $(sha256sum "${upscale_dir}/install.sh" | cut -d' ' -f1)"
# init.sh shows a component's log on failure only; the pinned line goes
# through the file it prints after every component that succeeded, so the CI
# build log carries the tag and the digest (see 60-stemsplit.sh).
echo "${upscale_line}" >> /ffmpeg_build_pins.log

log "Step 1: What the filter needs from the build"
# nm_ggml_cpu.h is installed by 48-whisper.sh, with the nm_ggml layer the
# filter takes its CPU variant, its GPU and its thread count from.
# nm_ggml_threads.h is copied here, as 66-lyricsalign.sh copies it for itself.
for need in "${PREFIX}/include/nm_ggml_cpu.h" "${PREFIX}/include/ggml.h" "${PREFIX}/include/gguf.h" "${PREFIX}/lib/pkgconfig/whisper.pc"; do
    if [[ ! -f "${need}" ]]; then
        log "  ✗ ERROR: ${need} is missing (48-whisper.sh must have run)"
        exit 1
    fi
done
cp /scripts/includes/nm_ggml_threads.h /build/ffmpeg/libavfilter/nm_ggml_threads.h \
    || { log "  ✗ ERROR: copying nm_ggml_threads.h into libavfilter failed"; exit 1; }
log "  ✓ the ggml headers are there"

log "Step 2: The filter's own install.sh puts it into the FFmpeg source"
upscale_install_log="$(mktemp)"
if ! bash "${upscale_dir}/install.sh" /build/ffmpeg >"${upscale_install_log}" 2>&1; then
    log "  ✗ ERROR: install.sh failed:"
    log -a < "${upscale_install_log}"
    rm -f "${upscale_install_log}"
    exit 1
fi
log "  ✓ $(tail -n 1 "${upscale_install_log}")"
rm -f "${upscale_install_log}"

# What install.sh promises, looked at once more from here.
if ! cmp -s "${upscale_dir}/src/vf_upscale.c" "${upscale_dst}"; then
    log "  ✗ ERROR: ${upscale_dst} is not the fetched file"
    exit 1
fi
if grep -q "^extern const FFFilter ff_vf_upscale;$" /build/ffmpeg/libavfilter/allfilters.c \
    && grep -q "vf_upscale.o" /build/ffmpeg/libavfilter/Makefile \
    && grep -q '^upscale_filter_deps="whisper"$' /build/ffmpeg/configure; then
    log "  ✓ Verified in allfilters.c, Makefile and configure"
else
    log "  ✗ ERROR: Verification failed: the filter is not registered in all three places"
    exit 1
fi

log "Step 3: Verifying configure actually resolves the dependency"
# The throwaway, scoped configure of 66-lyricsalign.sh, for the same reason:
# the lines above prove the text landed, not that configure enables the
# filter. It gets what each dockerfile's real configure passes; why each of
# those is needed is written down in 66-lyricsalign.sh.
up_target_os="${TARGET_OS}"
[[ "${TARGET_OS}" == "windows" ]] && up_target_os="mingw32"
up_ld_args=()
case "${TARGET_OS}" in
    darwin)
        up_extra_cflags="-arch ${ARCH} -mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET%.0}"
        up_extra_ldflags="${up_extra_cflags}"
        ;;
    freebsd)
        up_extra_cflags=""
        up_extra_ldflags=""
        chmod +x /scripts/includes/freebsd_link.sh
        up_ld_args=(--ld=/scripts/includes/freebsd_link.sh)
        ;;
    linux)
        up_extra_cflags="-static-libgcc -static-libstdc++"
        up_extra_ldflags="${up_extra_cflags}"
        chmod +x /scripts/includes/linux_link.sh
        up_ld_args=(--ld=/scripts/includes/linux_link.sh)
        ;;
    *) # windows
        up_extra_cflags="-static -static-libgcc -static-libstdc++"
        up_extra_ldflags="${up_extra_cflags}"
        ;;
esac
up_extra_libs="-lpthread -lm $(cat /build/extra_libflags.txt 2>/dev/null | tr '\n' ' ')"
[[ "${TARGET_OS}" == "freebsd" ]] && up_extra_libs="${up_extra_libs} -lmd"
up_cc_args=()
[[ -n "${CC:-}" ]] && up_cc_args+=(--cc="${CC}")
[[ -n "${CXX:-}" ]] && up_cc_args+=(--cxx="${CXX}")
up_check_log="$(mktemp)"
up_configure_rc=0
(
    cd /build/ffmpeg
    PKG_CONFIG_PATH="${PREFIX}/lib/pkgconfig:${PKG_CONFIG_PATH:-}" \
    CFLAGS="${CFLAGS} $(cat /build/cflags.txt 2>/dev/null)" \
    LDFLAGS="${LDFLAGS} $(cat /build/ldflags.txt 2>/dev/null)" \
    LINUX_LINK_CC="${CC:-}" FREEBSD_LINK_CC="${CC:-}" \
    ./configure \
        --arch="${ARCH}" \
        --target-os="${up_target_os}" \
        --cross-prefix="${CROSS_PREFIX:-}" \
        ${up_cc_args[@]+"${up_cc_args[@]}"} \
        ${up_ld_args[@]+"${up_ld_args[@]}"} \
        --enable-cross-compile \
        --pkg-config=pkg-config \
        --pkg-config-flags=--static \
        --disable-everything \
        --enable-gpl --enable-version3 \
        --enable-avfilter --enable-whisper \
        --enable-filter=upscale \
        --extra-cflags="${up_extra_cflags} -I${PREFIX}/include" \
        --extra-ldflags="${up_extra_ldflags} -L${PREFIX}/lib" \
        --extra-libs="${up_extra_libs}"
) >"${up_check_log}" 2>&1 || up_configure_rc=$?

if grep -q "Disabled upscale_filter" "${up_check_log}"; then
    log "  ✗ ERROR: configure disabled upscale_filter:"
    log "  $(grep "Disabled upscale_filter" "${up_check_log}")"
    rm -f "${up_check_log}"
    exit 1
fi
if [[ ${up_configure_rc} -ne 0 ]]; then
    log "  ⚠ WARNING: the throwaway configure did not run (exit ${up_configure_rc})."
    log "  ⚠ upscale's dependencies are UNVERIFIED on this platform; continuing."
    tail -n 40 "${up_check_log}" | log -a
elif ! grep -qw "upscale" "${up_check_log}"; then
    log "  ⚠ WARNING: configure ran but never mentioned upscale."
    log "  ⚠ upscale's dependencies are UNVERIFIED on this platform; continuing."
    tail -n 40 "${up_check_log}" | log -a
else
    log "  ✓ configure resolves the dependencies and enables upscale"
fi
rm -f "${up_check_log}"

exit 0
