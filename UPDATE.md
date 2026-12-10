# NoMercy FFmpeg - Release Updates

## Version History

### Unreleased

- **Breaking, Linux aarch64:** the `linux-aarch64` archive now uses the host's
  glibc and needs glibc 2.35 or newer (Ubuntu 22.04, Debian 12 and newer); it
  is no longer a fully static executable. This is the arrangement
  `linux-x86_64` has had since v1.0.46. On an older system the loader refuses
  the binary before FFmpeg starts.
  - **Why: security.** Up to v1.0.50 glibc was linked into the binaries from
    Ubuntu 24.04's cross package (`libc6-dev-arm64-cross` 2.39-0ubuntu8cross1).
    Ubuntu builds that package once and never updates it, so every release
    carried the glibc faults fixed since: 22 CVEs that Ubuntu's own package
    has fixed and 6 that have no fix yet (the list was in
    `docs/security/known-unfixed.md`), with no version to move to. The glibc
    is now the machine's own and gets its fixes from the machine's updates.
  - **Why: GPU drivers.** A driver loaded into a static glibc executable
    gives the process two C runtimes. That is the defect the x86_64 build had;
    with the host's glibc there is one.
  - Codecs and the C++ and OpenMP runtimes stay static; the archive ships no
    `.so` files and needs nothing installed besides glibc itself. Encoders,
    decoders, filters, hardware accelerators, muxers, demuxers, protocols and
    bitstream filters are the same lists as in v1.0.50, line for line.
  - How it is built: the glibc of Ubuntu 22.04's cross package (2.35) takes
    the place of the 24.04 one in the cross toolchain
    (`scripts/includes/glibc235_aarch64_setup.sh`), the link goes through
    `scripts/includes/linux_link.sh`, and the build stops on any import above
    `GLIBC_2.35` or any shared library besides glibc
    (`scripts/includes/verify_linux_runtime.sh`).
  - CI: a new `smoke-test` entry runs the archive on GitHub's ARM runner
    (real ARM hardware) in Ubuntu 22.04, Debian 12, Ubuntu 24.04 and Ubuntu
    26.04 containers: it has to start, transcribe with whisper on the CPU
    backend and encode H.264 on each (`tests/lib/glibc-hosts.sh`). Until now
    no CI runner had ever executed a linux-aarch64 build before the release
    candidate.
  - Measured on this build before the release candidate: the three programs
    need libc, libm and the runtime linker and import nothing above
    `GLIBC_2.35`; in Ubuntu 22.04, Debian 12, Ubuntu 24.04 and Ubuntu 26.04
    ARM containers the build starts, transcribes with whisper on the CPU
    backend and encodes H.264; against the v1.0.50 build on the same host,
    whisper's output is byte-identical and so is the output of 21 of 22
    encode, filter and mux jobs (the 22nd, a JPEG XL image, differs between
    two runs of one and the same binary). **All of this on emulated ARM
    (QEMU), not on ARM hardware.** x265 does not finish under emulation,
    with the v1.0.50 build either, so the full suite first runs on ARM
    hardware for the release candidate. Not run on an ARM GPU.
- **Security**, from the rechecks of 2026-11-28 and 2026-12-02 (every NVD
  record published or modified since 2026-11-21, every bundled version
  against the Debian tracker's fixed versions, the Rust and npm lock files
  against OSV):
  - **OpenSSL 4.0.3 -> 4.0.4** (released 2026-12-01), which fixes 15 CVEs:
    CVE-2026-88822, -88823, -95691, -95692, -107496 (advisory of
    2026-11-10), -35190, -107493, -124709 (11-17), -107494, -121482,
    -84785, -84786 (11-24), -120665, -120667, -123780 (12-01) and -120666
    (AES-SIV). One of them reaches FFmpeg as shipped: CVE-2026-123780, a
    TLS or DTLS **server** that keeps every ClientHello of a connection
    without limit. FFmpeg is that server with `-listen` on `tls`/`https`
    and in the WHIP muxer. On top of the tag the build applies the four
    security and memory fixes OpenSSL's 4.0 branch has gained since (they
    will be 4.0.5; none has a CVE id; `scripts/08-openssl.sh`): a read past
    the input in the ARMv8 AES-CBC-HMAC-SHA512 code (`b8dc0be`), a server
    that used a freed `SSL_CTX` after a callback replaced it (`8bd1118`), a
    server built with ECH that overwrote the TLS 1.2 downgrade sentinel of
    its ServerHello (`89f47a5`), and a URI subjectAltName with an embedded
    NUL that passed the name-constraint check as a shorter name (`23f87f6`).
    Two records of 2026-11-18 that no advisory names (CVE-2026-121481,
    CVE-2026-95690) are not fixed in 4.0.4 and stay in
    `docs/security/known-unfixed.md`.
  - **expat 2.10.0 -> 2.11.0** (Windows x64 only), which fixes
    CVE-2026-124317, -128241 and -134703. Three more are fixed with the
    commits of expat's master, which are in no release: CVE-2026-137992
    (`ae1ada35`), CVE-2026-141595 (processing time with many `#IMPLIED`
    attributes, `8c34d959`) and CVE-2026-141596 (a NULL dereference when a
    handler suspends the parser inside a CDATA section of an internal
    entity, `c30aaa27` and the two commits before it). The last two were
    merged upstream on 2026-12-02.
  - **glib 2.90.2: CVE-2026-140063** (GDBus) and **CVE-2026-86469**
    (`g_file_replace()` with `G_FILE_CREATE_REPLACE_DESTINATION` could go on
    to overwrite the file in place) are fixed with the commits of glib's
    main branch (`9e91282`, `375b6994`), which are in no stable release.
    Nothing in this build opens a D-Bus connection; the fixes are taken
    because they exist. The second commit does not apply to 2.90.2 as it is
    (glib's main had every tab removed from the file); the patch here is
    the same change against the 2.90.2 file.
  - **libffi 3.8.2 -> 3.8.3** and **pango 1.58.2 -> 1.58.3** (both released
    2026-12-04, neither with a CVE id). libffi: about seventy advisories of
    its own, among them wrong argument passing and stack bytes leaking into
    a returned struct on x86-64 and AArch64. pango: a buffer overflow with
    letter-spacing attributes and an out-of-bounds write with attribute
    ranges it did not check; librsvg hands the text attributes of an SVG to
    pango.
  - **FFmpeg 9.1: nine fixes of the `release/9.1` branch** that came after
    the 9.1 tag (they will be 9.1.1): the CAF demuxer rejects out-of-range
    priming and remainder frame counts, reads a constant-bitrate packet
    table that comes before the data (with a check on a packet count that
    would overflow) and keeps its place in a file read from a pipe; an HTTP
    response without a length that ends cleanly is the end of the file and
    not an I/O error; the libx265 encoder reports its frame reordering
    (`has_b_frames`); the LCEVC bitstream reader accepts a block without
    residuals; expressions no longer drop the minus in front of `root`,
    `taylor`, `while`, `random` and `randomi`; the HEVC decoder returns no
    frames of before a flush; NVENC accepts `-g 1`. None has a CVE id.
  - **FFmpeg 9.1: thirteen fixes that FFmpeg 9.0.3 has and 9.1 does not.**
    9.0.3 (2026-11-28) took them from master after 9.1 was branched, and
    they are not on `release/9.1` either. Found by comparing the 1004
    commits of 9.0.3 with the 9.1 branch; these are the ones in code this
    build compiles. One is a memory fault: **the v210 decoder could write
    past the row it decodes** on a CPU with AVX-512 (Ice Lake and newer),
    into the next row, the next plane or past the end of the frame's
    buffer (`5d04db5`; no CVE id). The others: a 32-bit shift by 32 in the
    native Opus encoder, two CAVS decoder fixes (coefficients of a failed
    block were reused; a picture that failed to decode was reported as
    decoded), chained Ogg Vorbis streams with a header over 64 KiB, 12-bit
    HEVC at QP 74 and 75 decoded with the wrong scale, DXVA2 / D3D11VA
    decoding with a pool of more than 127 surfaces (an assert, and wrong
    AV1 pictures on an AMD RX 9070 XT), three fixes of the Vulkan AV1
    encoder (key frames that did not decode on NVIDIA, a drifting picture
    with two references, a constant quantizer passed with rate control on)
    and three of the DASH demuxer on live streams. All 22 are applied
    unchanged by `scripts/69-ffmpeg-security-backports.sh`; each was
    applied in the build's order to the 9.1 source, and the files they
    change were compiled, except the DXVA2 one (Windows only) and the DASH
    demuxer (it needs libxml2), which this release's CI run compiles first.
  - **openjpeg 2.5.4: CVE-2026-6192** and **leptonica 1.87.0:
    CVE-2026-137063** are fixed with the commit of each project's master
    (`839936aa`, `c493a776`); neither project has a release with the fix.
    openjpeg also gets `91d08b11` of its master: an out-of-bounds write in
    the decoder when the TLM and SOT markers of a file disagree (no CVE
    id; FFmpeg uses openjpeg for encoding only).
  - **libcdio 2.4.0: CVE-2026-146825** (published 2026-12-07, a crash on a
    UDF image with a crafted file name) is fixed with the commit of
    libcdio's main branch (`cfe0528`), which is in no release. The code is
    in libudf, which the build compiles with the rest of libcdio but which
    nothing here links; the fix is taken because it exists.
    The build stops when a patch does not apply or the fix is not in the
    tree afterwards.
  - **whisper.cpp 1.9.1 -> 1.9.6** (see below) carries every memory-safety
    fix of 1.9.2 to 1.9.6 in whisper.cpp and in ggml, the library `whisper`,
    `stemsplit` and `lyricsalign` run on. Among them CVE-2026-17512 (a read
    past the end of very short audio), which the fixes this repository
    applied to 1.9.1 already covered, and fixes that could not be applied
    to 1.9.1: an out-of-bounds write in `ggml_acc` (CVE-2026-138094), a
    signed overflow in the bounds check of `ggml_roll` (CVE-2026-138092), a
    call through a null pointer on a Vulkan 1.0 loader, 32-bit arithmetic
    on output offsets in two Metal matrix-multiply kernels. The two patch
    files for 1.9.1 are
    gone; the build looks for nine of the fixes in the 1.9.6 source and
    stops when one is missing.
  - **libjpeg-turbo 3.1.0 -> 3.2.1** and **glib 2.88.4 -> 2.90.2** are past
    CVE-2026-75466 and CVE-2026-102038 (the latter is Windows only).
  - Mako 1.3.10 -> 1.4.2 in `tools/gpu-container` (three path-traversal
    advisories). That container is a development tool and is not shipped.
  - The npm client's lock file (`clients/npm`, #143): cross-spawn 7.0.6 ->
    7.1.2 (command injection on Windows when spawning batch files), the Vue
    compiler packages 3.5.39 -> 3.5.46 and minimatch 11.0.5 -> 11.0.10
    (three advisories). All are development dependencies of the client
    (lint and test tools); the published package has no dependencies.
    `npm audit` reports none left.
  - The same lock file (#145): Vite 8.3.4 -> 8.4.1 for CVE-2026-140097, a
    Vite development server reachable over the network that runs code a
    request hands it (8.3.0 to 8.3.6). Vite comes in through vitest. The
    record was in NVD and OSV on 2026-12-04 but not yet in GitHub's advisory
    database, so `npm audit` and Dependabot did not report it; OSV reports
    nothing for any package in the new lock file.
  - The same lock file, 2026-12-07: postcss-selector-parser 7.1.7 -> 7.2.1
    for CVE-2026-144684 (parsing time that grows with the square of the
    input; it comes in through eslint-plugin-vue). Again a record that
    `npm audit`, Dependabot and a version query at OSV do not report. The
    same update brings eslint 10.16.0, vitest 5.1.2 and @types/node
    26.6.11. One record has nothing to update to: CVE-2026-138148 in
    picomatch 4.0.7, the newest release (a `**` pattern does not match a
    name with a line break in it).
  - Every library that moved to a newer version in this release (the list
    below) was checked again at its new version on 2026-11-28, and the days
    since on 2026-12-02, 2026-12-07 and 2026-12-08: NVD, the
    Debian tracker, and the Rust lock files of librsvg 2.63.4 and rav1e
    0.8.1 against OSV. No new record reaches the binaries. On 2026-12-07
    every pinned version (about 130) was also compared with its project's
    newest release; what was behind is in this list.
  - New in `docs/security/known-unfixed.md`, with no fix anywhere: eight
    libxml2 records and two libvorbis records of 2026-11-25 (none in code
    FFmpeg calls), CVE-2026-137076 in FFmpeg, four older records of expat and
    openjpeg that were missing from the list, and two whisper.cpp records
    (CVE-2026-17513, CVE-2026-10298: the program stops on a crafted model
    file; upstream closed both as not planned). Of the 51 FFmpeg records
    published from 2026-11-24 to 2026-11-27, 49 are fixed in 9.1 and one is
    in filters this build does not have; none of the 72 FFmpeg records
    published or changed since has 9.1 in its range. The libbluray and
    cairo rows stay: the newest releases (1.5.2, 1.18.6) do not fix them.
- **whisper.cpp 1.9.1 -> 1.9.6** (ggml 0.15.1 -> 1.0.0), for `whisper`,
  `stemsplit` and `lyricsalign`.
  - **One visible change in the `whisper` filter:** a segment that ends at
    the end of the audio whisper was handed can end up to 9 ms earlier.
    whisper.cpp 1.9.6 clamps a segment's end to the audio it was given, in
    its own 10 ms steps. On the JFK clip with the default 3 s queue the
    three segments at a window's edge end at 2940, 5884 and 8828 ms; with
    1.9.1 they ended at 2944, 5888 and 8832 ms. Text, start times and the
    detected language are identical. The test that compares
    the default output with a reference build knows the clamp
    (`tests/lib/whisper.sh`, `tests/lib/whisper.ps1`).
  - What this repository adds on top of whisper.cpp is all carried over:
    the CPU variants picked at run time (`x64`, `sse42`, `ivybridge`,
    `haswell`; the ARM variants), Vulkan linked statically behind the
    loader shim with the crash guard, and Metal with the guard for Intel
    Macs (`scripts/includes/ggml-metal-intel-guard.patch`, redone for the
    1.9.6 source).
  - ggml's Vulkan backend needs a fourth symbol from the Vulkan loader
    (`vkGetDeviceProcAddr`); the shim provides it
    (`scripts/includes/vk_loader_shim.c`). The build now reads the list of
    loader symbols from the built library and stops when the shim lacks
    one. Before, a missing one surfaced much later as "whisper >= 1.7.5 not
    found".
  - ggml 1.0 renamed `ggml_mul_mat_set_prec` to `ggml_prec_set_acc`.
    stemsplit 2.0.1 calls the old name, so the build maps the old name onto
    the new one for the FFmpeg build (`scripts/60-stemsplit.sh`);
    `af_stemsplit.c` is the only source that uses it, and the mapping is not
    added once stemsplit uses the new name.
  - Build fix found on the way: two components that each added a compiler
    flag left `/build/cflags.txt` with two lines, and the line break ended
    up inside FFmpeg's `config.mak` (seen as `kmsgrab.c: drm.h not found`).
    `add_cflag` and `add_ldflag` now keep the file on one line.
- **Every bundled library that had a newer release is on it**, as far as the
  oldest supported systems allow (the exceptions are listed after this).
  - Video and image: dav1d 1.5.3 -> 1.5.5, SVT-AV1 4.1.0 -> 4.3.0, x265 4.1
    -> 4.2, libvmaf 3.1.0 -> 3.2.1, libjpeg-turbo 3.1.0 -> 3.2.1, libplacebo
    7.360.1 -> 7.387.0, shaderc 2026.2 -> 2026.5, SPIRV-Cross to `f11ba9f`,
    Vulkan headers 1.4.353 -> 1.4.370 (1.4.370 no longer names the
    `VK_KHR_portability_subset` extension, which FFmpeg 9.1 does; the build
    applies FFmpeg's own fix for that, `8538c65`), libvpl 2.16.0 -> 2.17.0,
    nv-codec-headers 13.0.19.0 -> 13.0.19.1, AviSynth+ headers 3.7.5 ->
    3.7.6, frei0r header 3.2.1 -> 3.7.1, tesseract 5.5.4 -> 5.5.5.
  - Audio: LAME 3.100 -> 4.0, fdk-aac 2.0.3 -> 3.0.0, Chromaprint 1.6.0 ->
    1.6.2.
  - Discs: libbluray 1.4.1 -> 1.5.2 (the two BD-J files in the archive are
    now named `libbluray-j2se-1.5.2.jar` and
    `libbluray-awt-j2se-1.5.2.jar`; 1.5.2 also stops reading a clip once it
    is past the end of its play item, so `bluray:` output can be shorter
    for a clip that is longer than its play item), libdvdread 6.1.3 ->
    7.1.1 and libdvdcss 1.4.3 -> 1.6.0 (both now built with Meson; their
    autotools builds are gone upstream), libcdio 2.3.0 -> 2.4.0, libgcrypt
    1.12.2 -> 1.12.4, libgpg-error 1.61 -> 1.62.
  - Text and SVG: fribidi 1.0.16 -> 1.0.18, fontconfig 2.18.1 -> 2.18.4,
    HarfBuzz 15.1.0 -> 15.2.0, glib 2.88.4 -> 2.90.2, cairo 1.18.4 ->
    1.18.6 (from 1.18.2 on macOS), pango 1.57.0 -> 1.58.3 (from 1.54.0 on
    macOS), librsvg 2.61.5 -> 2.63.4, libffi 3.8.3 (from 3.4.6 on macOS and
    from the 3.5.2 that glib's build fetched on the other platforms; now a
    pinned tarball everywhere), pixman 0.44.2 -> 0.46.4 (macOS), gettext 0.26 -> 1.0,
    libiconv 1.19 -> 1.19.1.
  - Linux desktop (ffplay, screen capture): xorgproto 2025.1 -> 2026.1,
    xtrans 1.5.2 -> 1.6.0, libXxf86vm 1.1.7, libXScrnSaver 1.2.5, libXrandr
    1.5.5, libXinerama 1.1.6, PulseAudio client 16 -> 17.0.
  - Rust: crossbeam-epoch 0.9.21 and anyhow 1.0.105 in rav1e.
  - Build images and toolchains: CUDA image 12.9.1 -> 12.9.2, the Ubuntu
    22.04 image the Linux glibc 2.35 sysroot comes from (new digest),
    llvm-mingw 20260728 -> 20261202 (Windows ARM64; LLVM 23.1.7).
  - Build scripts that changed with their library:
    - fribidi and libcdio build only the library; their programs and
      manuals need tools the build image does not have.
    - frei0r installs its header without running the project's CMake; 3.x
      wants OpenGL for a plugin this build does not make.
    - libbluray 1.5 renamed its internal AACS functions and its logging
      function. `scripts/17-libbluray.sh` brings this build's AACS glue to
      the new names and gives libbluray's `debug_mask` variable a name of
      its own; without that the macOS linker stops on a symbol libaacs
      defines too.
    - fontconfig 2.18.4 has its own code paths for Windows (`_vsnprintf_l`)
      and macOS (`<xlocale.h>`), which only its Meson build switches on.
      `scripts/09-fontconfig.sh` switches them on for the autotools build
      used here, after checking that the toolchain has them, and no longer
      patches the source.
    - librsvg is built without its `rsvg-convert` program, which is not
      shipped and no longer links on Windows against glib 2.90.
    - SVT-AV1 4.3.0 on Windows ARM64: the new optional ARM CRC32 kernel is
      off, like the other optional kernel sets there (the C version runs).
    - whisper.cpp 1.9.6 embeds the Metal shader source as 36 parts instead
      of one. The build check that measures the embedded bytes now measures
      each part against the kernel file it comes from.
- **Not updated, each for a reason that would break an existing system:**
  - CUDA 13: it drops the GTX 10 series (Pascal) and needs driver 580 or
    newer. The build stays on CUDA 12.9.
  - nv-codec-headers 13.1: needs driver 610. 13.0.19.1 keeps the floor at
    driver 570.
  - FreeBSD sysroot 14.5 / 15.1: binaries would import symbols FreeBSD 14.3
    does not have. The sysroot stays 14.3.
  - macOS SDK 26.1: tried and taken back. With it, libraries switch on code
    for macOS 26 behind an availability check (FreeType's new font driver
    was the first), and this cross build answers every such check with
    "available" (`scripts/includes/darwin/00-platformversion.sh`), so that
    code would run on older macOS too. The SDK stays 15.1, with macOS 10.13
    (Intel) and 11.0 (Apple Silicon) as the oldest systems.
  - OpenSSL 4.1: it no longer falls back to a certificate's Common Name, so
    HTTPS servers with a CN-only certificate would stop verifying. The 4.0
    branch has the same security fixes.
  - AMF headers 1.5.3: they name a newer AMD driver, and FFmpeg 9.1 uses
    nothing they add.
  - libaacs 0.12.0: the key handling this build replaces changed upstream
    and has to be redone for it first; 0.11.1 has the one known fix applied.
- **Not updated, for another reason:**
  - osxcross (the macOS cross toolchain, pinned at `ce3a5af9` of
    2026-12-03): its master gained 23 commits on 2026-12-04 and -05 that
    rewrite the compiler wrapper every macOS compile and link goes through.
    It has no releases; the pin moves once that rewrite has settled.
  - The Trivy scanner program inside the pinned `trivy-action` (0.70.0;
    0.77.0 exists): it runs on the runner next to the Docker Hub push
    login, and the vulnerability data it uses is fetched fresh at every
    run either way.
  - The Python packages of the developer tools under `tools/` (model
    converters, the GPU container): none has an advisory at its pinned
    version, and each converter is pinned to reproduce a model file.
- **Fixed: the `ffmpeg` tool lost frames when a stream changed halfway
  (#150).** When a video changes size, or audio changes layout or sample
  rate, the tool builds the filtergraph anew. It freed the old graph without
  ending it. A filter that is a frame behind lost the frame it held: `yadif`,
  `bwdif`, `upscale` with a video model, the last samples of a resampler.
  `reverse` and `areverse` lost everything they held. At a constant frame
  rate the hole was filled with a copy of the next frame (`dup=1` in the
  log). The old graph is now ended first, the way the end of a file ends it,
  and what it was holding goes to the output
  (`scripts/includes/ffmpeg-reinit-flush.patch`, applied by
  `scripts/71-ffmpeg-reinit-flush.sh`). It is a patch of our own: FFmpeg has
  not fixed this (master of 2026-12-06 frees the graph the same way; open
  there as issues 20981, 24690 and 25314 on code.ffmpeg.org, and the manual
  says under `-reinit_filter` that buffered frames are lost).
  - A file without such a change is encoded exactly as before.
  - The frames are only passed on when it is certain they are frames the old
    graph was holding. In every other case the output is what it was before:
    graphs that never end by themselves (`apad`, `tpad=stop=-1`, `loop=-1`),
    padding and echo tails, filters that move or restart timestamps, more
    than 16 video or 256 audio frames held, and hardware frames.
  - `tile` and `thumbnail` now give out their partly filled batch at a
    change, as they do at the end of a file.
  - `NOMERCY_REINIT_FLUSH=0` in the environment switches the new behaviour
    off.
  - Tested with `tests/reinit-flush.test.sh` (49 checks: 12 that fail without
    the patch, 34 commands that must give byte for byte what they gave
    before, 3 others), with all of FATE including its sample suite (5866
    tests) and with the address sanitizer, in a small build of FFmpeg 9.1 on
    Linux x86_64, with stock filters. The test now runs in CI's smoke job
    against every archive the runner can execute: in the two test builds of
    2026-12-10 (runs 48430328617 and 48491910006) it passes on linux-x86_64,
    linux-aarch64, windows-x86_64, darwin-x86_64 and darwin-arm64. The
    Windows build of the test run of 2026-12-09, which lacks the patch,
    fails the same 12.
  - Not covered: hardware decoding and hardware filters (unchanged: a
    hardware deinterlacer still loses its frame); a holding filter in front
    of endless padding; `overlay` and `amix` with two live inputs are mended
    only when the inputs happen to be level at the change.
  - With the `upscale` filter's video model, measured by the filter's project
    in its own build with this patch: four frames of one size and three of
    another give all seven, byte for byte those of the two parts alone. The
    filter's suite asks for that from upscale 0.1.1 on, in a tool that has
    the patch.
- lyricsalign 1.3.1 (#151): a GPU that was listed and does not start is no
  longer taken for the GPU. With `use_gpu=1` the filter then named the GPU in
  its log and in `lavfi.lyricsalign.backend` while the work ran on the CPU, on
  a second CPU backend that had ggml's own thread count and not `threads`. It
  now warns `the GPU device did not start; running on the CPU`, reports `cpu`,
  and computes on the CPU backend that has the thread count. The output does
  not change. Found by reading, while the upscale filter was written. Shown
  with a GPU that is listed and refuses to start (a fake device in ggml's
  registry, `tools/ggml-variants/fake-gpu.c`), in a small native build of
  FFmpeg 9.1 with the filter: before, the log named the GPU; after, the
  warning and `cpu`. The other cases (no GPU, a GPU that starts, `use_gpu=0`)
  log the same before and after, and the address sanitizer's allocator finds
  no leak. Not run with a real model in that build.
- lyricsalign 1.3.0, silence (#142): a phone cannot stand where nobody sings.
  A forced alignment has to put every phone somewhere, and nothing told it
  that a frame in which the vocal stem is digital silence cannot hold one. On
  a song with an instrumental break of 27 s a sentence that is sung four
  times was placed 23.8 s early, inside the break, where the stem was at
  -90 dBFS; the agreement check did not catch it, because the check signal
  has the band playing there and its alignment made the same mistake. Now a
  20 ms frame in which the **vocal stem** is below a floor can only be
  blank, in both alignments (the check signal is judged by the level of the
  vocals too, which is the point).
  - New option `silence_floor` (float, dBFS, -200 to 0, default `-70`).
    `silence_floor=-200` turns the rule off and places every phone as
    v1.0.50 did.
  - The header line of the JSON Lines has a new field next to `written`:
    `"silent_frames": N`, the number of frames of the vocals the rule made
    blank. A caller that reads the header by key is not affected; one that
    compares the header as text sees the new field.
  - Measured by the method the filter was ported from, on RoFormer stems
    (the numbers are in the issue): on JamendoLyrics (79 songs, hand-timed)
    lines within 0.2 s go from 3068 to 3120 and lines over 1 s from 21 to
    16; of the 3123 lines kept either way three move, the three repeats
    named above, to within 0.2 s. On the twelve hand-verified tracks 594
    goes to 596 and nothing moves. At -70 and -60 dB only silence is under
    the floor; from -50 dB up quiet singing is, and lines that were right
    start to move. With Spleeter stems -70 dB changes one line, for the
    better.
  - Tested here: a unit test on the placement (emissions over sound,
    silence, sound, with the first phone likeliest in the silence: without
    the rule it is placed there, with it where somebody sings, and no phone
    and no star stands on a frame under the floor), and with the real model
    the JFK clip, 12 s of digital silence and the clip again, with the
    sentence twice and a tone as backing: both sentences are on the speech,
    23 s apart, no word is in the gap, and `silent_frames` is the gap's 600
    frames plus the clip's own three, twice. The JFK line itself is written
    the same with the rule and without. The benchmark numbers are for the
    lyrics-creator project to measure on the release.
- lyricsalign 1.2.0, long walk-backs (#141): after a pause of 1 s, and on the
  first line, a line's start walks back from its first phone through the
  vocal's level, by at most 0.8 s. A walk of more than 0.3 s has not found an
  onset: a voice does not take that long to rise, so the walk went through a
  hum, a breath, the tail of the previous line or a second voice. Such a
  line now starts at most 0.1 s before its first phone. `long_walkback`
  (float, 0 to 0.8, default `0.3`) is that threshold in seconds;
  `long_walkback=0.8` leaves every walk as it was and writes every line as
  v1.0.50 did. A line walked back 0.3 s or less is written exactly as
  before, the words of a line do not move, and `lead_in` is still the first
  phone minus the written start. Measured by the lyrics-creator benchmark on
  v1.0.50's own output, on 3528 hand-timed lines (the 12 reference tracks
  with two kinds of stems, and the 79 songs of JamendoLyrics MultiLang,
  which the filter was never tuned on): of the 46 lines walked back more
  than 0.3 s, 39 were not within 0.2 s of the reference, and all 18 on
  JamendoLyrics. Expected with the rule, lines within 0.2 s: 519 of 551 and
  610 of 651 on the reference tracks (were 516 and 605), 2265 of 2326 on
  JamendoLyrics (was 2247). Two tracks lose lines: one goes from 34 to 32
  where the singer draws out a first syllable, one loses a line that is 2 s
  late either way. Tested here: unit tests on synthetic envelopes, and with
  the real model a hum in front of the first word of the JFK clip (the
  start goes from 0.38 s before the first phone to 0.10 s; the JFK clip
  itself, walked back 0.02 s, is written the same with either setting). The
  benchmark numbers are for the lyrics-creator project to measure on the
  release.
- beatdetect 1.7.0 (v1.0.50 had 1.4.1). The build takes the newest release
  of the filter, so there is no change in this repository for it; what
  changed in the filter is in its own changelog. In short, read from its
  source:
  - 1.6.0 (2026-12-07) takes the vote on which beat is beat one along the
    beat list where the list leaves the grid's count, which is what a track
    with a moving tempo does; with `beats=1` the filter writes two new
    metadata keys, `lavfi.beatdetect.bars<N>` (the times of the beats that
    are beat one) and `lavfi.beatdetect.bars_confidence`.
  - 1.7.0 (2026-12-08) checks the whole-track tempo against the tempo each
    30 s window reads: where the windows agree on one and the whole-track
    tempo is not it, the tempo is chosen again among the octaves of theirs.
    And a grid that stands half a beat off the beat (on a syncopated bass)
    is found by the band above the bass and moved onto the beat.
  - The options, the metadata keys and the FFmpeg functions it calls are
    those of 1.6.0; 1.6.0's were those of 1.5.0 plus the two new keys.
  - 1.6.0 was built on all seven platforms by a CI test build on 2026-12-07
    (run 47873557515, every smoke test passed); 1.7.0 is first built by this
    release's CI run. keydetect (1.6.0) is unchanged.
- stemsplit 2.0.2 (it was 2.0.1): on a Mac, Spleeter with `use_gpu=1` runs
  on the CPU and says so in one warning (`GPU device 0 is '<device>', a Metal
  device, where Spleeter's network runs slower than on the CPU; running on
  the CPU.`). That is what every release so far did there, for another
  reason: ggml's Metal backend could not run one operation of the network
  (PAD with padding before the data), so the filter fell back. ggml 1.0,
  which this release moves to, runs that operation, and the network then ran
  on Metal for the first time: 59.8 s against 1.2 s on the CPU for 30 s of
  audio on an Apple M4, with the same output, and a failed run on GitHub's
  virtualised Mac (CI run 47269716518). The filter now leaves a Metal device
  closed for Spleeter. Nothing changes on other machines: `use_gpu=auto`
  never took a GPU for Spleeter, and a Vulkan card still runs it under
  `use_gpu=1`.
- ggml filters, the Vulkan path (#148): the shared layer (`nm_ggml_cpu.h`)
  has two new functions, `nm_ggml_vk_request()` and `nm_ggml_vk_path()`.
  - Why: `upscale` (its `gpu_exact`) and `stemsplit` each set ggml's
    variables themselves (`GGML_VK_DISABLE_COOPMAT`,
    `GGML_VK_DISABLE_COOPMAT2`, `GGML_VK_DISABLE_F16`). That comes too late
    when another ggml filter of the same command looked for the GPU first,
    and the filter then does not know which path it computes on.
  - A filter asks in its `init()`, before any GPU is looked for, for a path
    without cooperative matrices (`NM_GGML_VK_NO_COOPMAT`) or without 16-bit
    floats (`NM_GGML_VK_NO_F16`). The layer sets the variables and leaves a
    variable the user set as it is. Afterwards a filter can ask which path
    the process has. A request that comes too late is refused, and the filter
    is told.
  - It is still one path for the whole process: ggml 1.0.0 reads the
    variables once per device, when the device first starts, and keeps the
    result for every backend on it (read in its source; a path per filter
    would take a patch to ggml of an estimated 80 to 150 lines, not written).
  - Who uses it: `upscale` from 0.1.1 on, which this release takes (see the
    upscale entry). `stemsplit` 2.0.2 still sets the variables itself, until
    its next release. `whisper` and `lyricsalign` do not use the functions
    and behave as before. On macOS (Metal) both functions answer -1 and do
    nothing.
  - Tested with `tools/ggml-variants/vk-path-test.sh` against the real ggml
    1.0.0: 61 runs on Linux (with a fake GPU in ggml's registry, and with
    lavapipe), 12 on Windows with an RTX 3070. A request in time changes the
    path the device takes (difference from the CPU 0.0078 at ggml's default,
    0.000003 with both flags, for one matrix product); a late one changes
    nothing and says so. All seven platforms build it (test builds of
    2026-12-10).
  - With upscale 0.1.1 in the Windows x86_64 archive of run 48491910006, on
    an RTX 3070: the default gives the CPU's picture to 0.0000029 and
    reports `no_coopmat`; `gpu_exact=0` is off by 0.0092 and reports
    `default`. Not run in a release binary: a request that comes too late.
- CI: the upscale filter's tests also run on linux-aarch64 (#149), in the
  smoke entry on GitHub's ARM runner, the only one that executes that build:
  every model against PyTorch's pictures, on the CPU, which there is ggml's
  NEON code under Linux. Until now the filter was built for linux-aarch64 and
  never run. windows-aarch64 and FreeBSD stay unrun: no CI machine executes
  those builds. Before the first CI run of this step: the linux-aarch64
  archive of the test build of 2026-12-09 in an emulated ARM64 Ubuntu 24.04
  container passes the suite, 73 passed and 0 failed, at the CPU level
  `armv8.2+dotprod+fp16+i8mm`. On the ARM runner itself, in the test builds
  of 2026-12-10: 73 passed with upscale 0.1.0 and 78 passed with 0.1.1, 0
  failed.
- CI: a push to Docker Hub that fails no longer costs a second build. The
  build command pushed the image itself, so a push that timed out counted as
  a failed build and everything was built again, on a forced rebuild without
  a cache: the base on 2026-12-09 (3 h 37 for two lost connections) and
  freebsd-x86_64 on 2026-12-10. The build now only builds; the push is its
  own step and is tried up to eight times per tag over about 35 minutes,
  with the image staying on the runner. `tests/docker-build-retry.test.sh`
  runs the workflow's own lines with a registry that fails: 20 cases. In
  test build 48491910006 the base and all seven platforms were built once
  and pushed at the first try.
- CI: the smoke test unpacks a Windows archive without `unzip` when the
  runner has none. GitHub's Windows image of 2026-12-07 has no `unzip` on the
  shell's PATH: the windows-aarch64 smoke entry of the test build of
  2026-12-10 failed there before it tested anything, while windows-x86_64,
  on the image before it, unpacked. Windows' own `tar.exe` reads zip files
  and is the second way now, in the unpack step and where the stemsplit
  check unpacks the previous release (`tests/lib/stemsplit-assets.sh`). Run
  here with the workflow's own step, with `unzip` and with it hidden. Not
  yet met in CI: the Windows entries of the next run got the older image.
- CI: the release job reports whether each archive is byte for byte the one
  the release candidate carried (a warning, never a failure). Verify RC tests
  the candidate and not the release, so this is what says the tests cover
  what is published.
- CI: the upload of the Trivy results uses `github/codeql-action` v4 (v3
  stops working in December 2026) and the stemsplit checks use
  `actions/setup-python` v7.
- Build: the lyricsalign dependency check (`scripts/66-lyricsalign.sh`, step
  4) now runs on every platform. It is a scoped configure that fails the
  build when configure would leave `lyricsalign` out. It only reached that
  verdict on windows-x86_64; on the other six platforms configure stopped
  before it and the script warned and went on, since the filter was added.
  Two causes: the call did not pass `--pkg-config=pkg-config`, so configure
  looked for a `<cross-prefix>pkg-config` that is missing or does not search
  our prefix and never found whisper; and on Linux it still linked fully
  static, which the Linux builds stopped doing. The call now passes what the
  real configure passes. Measured in the post-init image of all seven
  platforms: 1 of 7 verified before, 7 of 7 after, and a wrong dependency
  name now stops the build on platforms where it only warned. The shipped
  filter is not changed: the real configure enabled it all along. All seven
  platforms were rebuilt with the change: each archive holds the same files
  as before, each `ffmpeg` is the same size and carries `lyricsalign`, and
  on Linux x86_64 and Windows x86_64 the lists of filters, encoders,
  decoders, hwaccels, muxers, demuxers, protocols, bitstream filters and
  devices are identical.
- Build: every source the build downloads now comes from the organisation's
  sources mirror (<https://github.com/NoMercy-CI-Mirrors/sources>), one file
  per source, used only if its SHA-256 is the one written in the build file.
  - Why: the base image cloned 55 repositories from GitHub and the platform
    builds another 38 between them, plus submodules. GitHub refuses a burst of
    that size from one address, and the refusal looks like a missing
    repository ("could not read Username for 'https://github.com'"). On
    2026-12-04 a build stopped on it in the clone of libbluray, after five
    retries over five minutes, while the same clone worked from elsewhere.
    The two builds before it had stopped in the submodules of OpenSSL (git
    could not update `gost-engine` on the runner).
  - A git source is now `<name>-<version>.tar.gz` in the mirror: the directory
    the build's own `git clone` command gave, `.git` included, with the
    submodules the build fetched afterwards (shaderc's dependencies,
    libplacebo's and libjxl's submodules, glib's gvdb, pcre2's sljit for
    macOS). The build file says `fetch-source <release> <sha256> <directory>`.
    93 sources. Each was fetched back from the mirror with the build's own
    helper and compared with the clone it was made from: no file differs.
  - The files that were downloads already (release tarballs, the mingw-w64
    D3D12 headers, llvm-mingw) are in the mirror under their own names and
    are tried there first, then at their origin, with the same SHA-256.
    New in the mirror for this: OpenSSL, libiconv 1.19.1, LAME 4.0, gettext
    1.0, fribidi, expat, libffi, fdk-aac, llvm-mingw and the two headers.
  - OpenSSL comes from its release tarball instead of a clone with sixteen
    submodules the build never used. Each of the tarball's 6052 files is byte
    for byte the file at the tag.
  - Three sources that followed a branch are fixed at the commit they had on
    2026-12-04: x264 (`stable`, b35605ac), libxml2 (branch `2.15`, 96498992,
    which is v2.15.4) and osxcross (ce3a5af9).
  - The four NoMercy sources (beatdetect, keydetect, stemsplit, OmniDrive)
    are still taken at their newest release, and now from the mirror first
    and from Forgejo's API second. Forgejo's web route, which the build
    used, began on 2026-12-05 to answer with a "Making sure you're not a
    bot!" page, and a windows-x86_64 build stopped on it after two and a
    half hours.
  - Not in the mirror: the macOS SDK (Apple's licence does not allow passing
    it on) and what package managers fetch (Ubuntu and Alpine packages, Rust
    crates, Meson).
  - A version bump needs its file in the mirror first:
    `tools/mirror-sources/README.md`.
- **FFmpeg 9.0.2 → 9.1.** Built from the release tarball, so `ffmpeg
  -version` says `9.1`. **The archives are now named `ffmpeg-9.1-<platform>…`**
  (they were `ffmpeg-9.0-…`): a download that names the full file has to
  follow; a download that picks the asset by platform name keeps working, and
  so does the npm client. Everything of ours was rebuilt on 9.1 and compared
  with v1.0.49 on the same inputs: HLS (TS, subtitles, closed captions,
  encryption, PQ and HLG master playlists), spritevtt, chapters_vtt,
  keydetect, trailingsilence, rubberband, `dvdread:`, VobSub and HEVC alpha
  give byte-identical output, and so did beatdetect before its own change
  below. What does change comes from FFmpeg 9.1 itself and is kept as it is:
  - **Built-in AAC encoder (`-c:a aac`) rewritten.** The output bytes differ
    and it is faster (stereo about twice as fast in our measurement). New
    options `aac_rc`, `aac_nmr_speed` and `aac_allow_71wide`; the default
    coder is now `nmr`. `libfdk_aac` is unchanged.
  - **MP4 and fragmented MP4 (also HLS fMP4 and DASH):** the last audio
    sample of a file or fragment is written with its full frame duration.
    The decoded audio is the same, sample for sample; the files differ by a
    few bytes.
  - **ffprobe:** the csv writer no longer ends a line with a comma;
    `-show_entries stream=…` prints each stream once for inputs with
    programs (MPEG-TS, HLS), where it printed them twice; streams have a new
    `seek_preroll` field and the json field order moved. A parser that reads
    by field name is not affected.
  - A lone MPEG-TS segment probes with score 50 where it was 100. The
    `asf_o` demuxer is gone; upstream's new muxers, demuxers, filters and
    bitstream filters are in.
- **whisper: `language=eval` and `language=lock`, and a `language` field per
  line.** Both are FFmpeg 9.1's additions to the filter, merged into ours.
  `eval` detects the language again for every window (what `auto` does),
  `lock` detects it once and transcribes the rest of the stream in that
  language. Every JSON line now carries `"language"`: the language whisper
  used for that window. The stream-level `detected_language` line and the
  `lavfi.whisper.language` metadata are unchanged.
- **Metal on Intel Macs.** The darwin-x86_64 build now carries ggml's Metal
  backend, as the darwin-arm64 build does, and the filters that run on Metal
  on Apple Silicon follow the same rules here. It is used only when the Mac's
  default GPU is a discrete one that reports Metal 3 (AMD Vega and the Radeon
  5000 and 6000 series, on macOS 13 or later). An Intel Mac with integrated
  graphics only stays on the CPU, as before. `NOMERCY_GGML_METAL=1` takes the
  default GPU regardless; `NOMERCY_GGML_GPU=0` keeps every filter on the CPU.
  **Not run on an Intel Mac before this release**: that the result equals the
  CPU's and that it is faster is not measured yet.
  `tools/metal/check-intel-mac.sh` measures both on such a Mac.
- **Security: FFmpeg 9.1 fixes 121 of the 125 CVEs that were open against
  9.0.2**, and CVE-2026-133519 (dvdvideo demuxer). Three more have a fix on
  FFmpeg's master that 9.1 does not carry and are applied here
  (`scripts/69-ffmpeg-security-backports.sh`): CVE-2026-125243 (JPEG-LS
  decoder) and CVE-2026-125208 / CVE-2026-125270 (V4L2 buffers). One has no
  fix anywhere yet; see `docs/security/known-unfixed.md`.
- **beatdetect 1.4.1: the beats before the first lock and after the last are
  on the track's grid (#138).** Where a track opens or ends without its
  beat (silence, a tone, pads, a voice) the beat list followed whatever
  moved: on the track of the issue it ran half a beat out for 34 s and then
  slid onto the kit over 28 beats. Two changes in the filter:
  - A stretch without the beat no longer becomes a tempo segment of its own
    (`tempo_segmentN`). A tone ahead of a kit at 128 read 142.9 BPM, and the
    beat list ran through it at that tempo.
  - The beats before the first lock and after the last are counted from the
    lock, on the line through its heard beats, wherever the tracker's own
    were more than a 16th of a beat off it. A lock that is not straight over
    64 beats (a drummer) is left as it was.

  **Values move** in `beatsN`, `tempo_wander`, `no_pulseN` and
  `tempo_segmentN` on tracks with such a stretch; on 48 library tracks 36
  beat lists change, most by the few beats before the first hit or after
  the last. `bpm`, `confidence`, `beat_offset_ms` and the bar do not move.
- **Security, rechecked 2026-11-22.** Fixed in this build:
  - CVE-2026-116840 in ggml's GGUF loader, which `stemsplit` and
    `lyricsalign` open their models with: a tensor size near the top of the
    address range passed the size check. whisper.cpp stays 1.9.1 with the
    fix of 1.9.5 applied (`scripts/includes/whisper-security-backports.patch`).
  - CVE-2026-133306 in libaacs: the path resolver wrote past two buffers on a
    disc path through a symbolic link. No libaacs release has the fix, so
    the fix of its master is applied (`scripts/includes/libaacs-path-bounds.patch`).
  - RUSTSEC-2026-0592 in the `url` crate of librsvg: 2.5.7 → **2.5.9**.

  New in `docs/security/known-unfixed.md`, without a fix to move to: five
  OpenSSL records of 2026-11-18 that wait for 4.0.4, five libstdc++ records
  that Ubuntu 24.04's GCC 13 has no fixed package for, and glibc 2.39 as it
  is linked statically into the linux-aarch64 binaries (22 CVEs fixed in
  Ubuntu's native package that the cross package does not have, in every
  linux-aarch64 release so far).

- **Auto-create directories now covers every file ffmpeg writes (#134).**
  Until now the folder was only created for files a muxer opens itself
  (image2, HLS), so `ffmpeg -i in.mkv out/new/o.mp4` still failed with "No
  such file or directory". Missing parent folders are now created for:
  - every output through the file protocol: the main output of every format,
    segment, HLS, image2, tee, spritevtt, chapters_vtt and muxer side files;
  - the two-pass log (`-passlogfile`), `-report` and `-vstats_file`;
  - filter stats files (psnr, ssim, xpsnr, ssim360, vmafmotion, loudnorm,
    signature, deshake, vidstabdetect, paletteuse, curves, firequalizer);
  - the files libx264 and libx265 write themselves (stats, `dump-yuv`, `csv`,
    `analysis-save`), however they are set, and the libvmaf `log_path`.

  `pipe:`, network protocols and files opened for reading never create a
  folder. A failed mkdir never hides the real error of the open.
- **libvmaf works without a model file.** Every earlier release shipped
  libvmaf without its built-in models (the build tool that embeds them was
  missing and the build skipped them silently), so a plain `libvmaf` filter
  failed with "could not load libvmaf model". The models are compiled in
  again, and the build now stops if they are missing. The bootstrap model
  set `vmaf_b_v0.6.3` still does not load.
- **New: the `rubberband` filter (Rubber Band 4.0.0, `--enable-librubberband`)
  on every platform.** It changes tempo and pitch independently of each
  other and can keep the formants, for example `rubberband=tempo=1.05` (5 %
  faster, same key) or `rubberband=pitch=1.0595` (one semitone up, same
  length). `atempo` only changes the tempo. Statically linked; macOS uses
  Apple's vDSP for the FFT, the other platforms the built-in one. Two
  changes to FFmpeg's filter:
  - `engine=finer` selects Rubber Band's R3 engine (higher quality, more
    CPU); `engine=faster` (R2) stays the default, as upstream.
  - No delay: the output starts in step with the input and is exactly
    input length ÷ tempo samples long. Upstream FFmpeg leaves the
    stretcher's start delay in, up to 32 ms in our measurements; it is now
    within 5 ms (the stretcher's own window smear).
- **New: libsoxr 0.1.3 (`--enable-libsoxr`)**, the SoX resampler, for
  `aresample=resampler=soxr` on every platform.
- **Security, rechecked 2026-11-17:** libva 2.23.0 → **2.24.1**
  (CVE-2026-56438, Linux; the record said "all versions", but 2.24.0 has the
  fix); in rav1e's Rust dependencies crossbeam-epoch 0.9.18 → **0.9.20**
  (RUSTSEC-2026-0204) and anyhow 1.0.98 → **1.0.103** (RUSTSEC-2026-0190).
  OpenSSL's advisory of 2026-11-17 adds three Low CVEs that wait for 4.0.4,
  like the five of 2026-11-10; see `docs/security/known-unfixed.md`.
- **Documentation moved to the
  [Wiki](https://github.com/NoMercy-Entertainment/nomercy-ffmpeg/wiki/Home):**
  one page per component. The README is an overview with links, and there
  is a contributor guide (CONTRIBUTING.md) and a security policy with
  private vulnerability reporting (SECURITY.md).

- **Security: every bundled library with a known CVE that upstream has fixed
  is on the fixed release.** Checked 2026-11-12 against the CVE records, OSV,
  the Debian tracker and NVD, for every library linked into the binaries.
  - FFmpeg 9.0 → **9.0.2** (the archives keep the `ffmpeg-9.0-` name, so no
    download URL changes; `ffmpeg -version` says 9.0.2)
  - OpenSSL 4.0.0 → **4.0.3**; libsrt 1.5.5 → **1.5.7**; libass 0.17.4 →
    **0.17.5**; libaom 3.13.3 → **3.15.3**; libvpx 1.16.0 → **1.17.0**
  - libjxl 0.12.0 → **0.13.0** (brotli 1.2.1 inside); zlib 1.3.2 → **1.4**;
    freetype 2.14.3 → **2.15.0**; harfbuzz 14.2.0 → **15.1.0**; libpng 1.6.47
    → **1.6.59**; libtiff 4.7.0 → **4.7.2**; giflib 5.2.2 → **6.1.3**
  - librsvg 2.61.3 → **2.61.5**; glib → **2.88.4**; gdk-pixbuf → **2.44.8**;
    pcre2 10.44 → **10.49**; expat 2.6.4 → **2.10.0**
  - libdvdnav 6.1.1 → **7.0.0**; zvbi 0.2.44 → **0.2.46**; tesseract 5.5.2 →
    **5.5.4**; libX11 1.8.13 → **1.8.14**, libXi 1.8.2 → **1.8.4**, libXrender
    0.9.12 → **0.9.13**
  - whisper.cpp stays **1.9.1** with three security fixes of 1.9.5 applied
    (CVE-2026-110810 among them, `scripts/includes/whisper-security-backports.patch`):
    1.9.5 also moves ggml by 773 commits, and ggml is what whisper, stemsplit
    and lyricsalign were measured on.
  - Found while checking: on Windows x64 and Linux x64 glib was built with
    `--wrap-mode=forcefallback`, which compiled glib's own zlib 1.3.1 and
    pcre2 10.44 into the binaries whatever the pins said. glib now takes both
    from the build, and the step fails if it falls back to a wrap.
  - The HLS muxer sources this build ships (`scripts/includes/hlsenc.c`,
    `codecstring.c`, `hlsplaylist.c/.h`, the #12 master-playlist work) are
    whole-file copies. They are now FFmpeg 9.0.2's files plus our changes,
    by a three-way merge: a 9.0-based copy would have reverted 9.0.2's fix
    of two buffer overruns in hlsenc.c's playlist parser (`URI="..."` and
    `IV=0x...` of an existing playlist). The build now checks the SHA-256
    of the upstream file each copy is based on, also for `af_whisper.c`, and
    stops when FFmpeg's file is a different one.
  - glib 2.88 takes three WinRT headers from the toolchain that the
    windows-x86_64 mingw-w64 (11.0.1) lacks. On that toolchain one upstream
    commit, the one that dropped glib's own definitions of them, is reverted
    (`scripts/includes/glib-win32-own-winrt-definitions.patch`); the rest of
    glib is 2.88.4, which no 2.86 release matches for CVE-2026-15588 and
    CVE-2026-16118.
  - **Known CVEs without an upstream fix yet** are listed in
    `docs/security/known-unfixed.md`: 125 in FFmpeg 9.0.2 (every record says
    "through 9.0.2" and no newer FFmpeg release exists; 12 of them are in code
    these builds do not compile), 5 in OpenSSL 4.0.3 (fixed in 4.0.4, not
    tagged yet), and 15 in other libraries whose newest release still has
    them.
- **Breaking, stemsplit 2.0.0:** `use_gpu` defaults to `auto` (it was `0`).
  Spleeter is unchanged: `auto` never takes a GPU for it, same bytes, same
  log lines. A RoFormer run that names no `use_gpu` now takes a GPU that
  passes the filter's checks; on a machine without one it is the CPU run,
  byte for byte, with a few device lines more in the log. `use_gpu=0` gives
  the behaviour of 1.x. Also in 2.0.0: `auto` takes cards with a
  half-precision path (an RTX 3070), because the filter now sets
  `GGML_VK_DISABLE_COOPMAT=1` and `GGML_VK_DISABLE_F16=1` for its process
  itself (process-wide: a `whisper` filter on a GPU in the same ffmpeg
  process is about 3.5 times slower, so run it in another process);
  `cpu_fallback=0` refuses a RoFormer run that would compute on the CPU;
  `cpu_assist` (on by default) lets the CPU compute chunks beside a GPU.
  This release ships stemsplit 2.0.1, which is 2.0.0 with two of its own
  suite checks fixed for machines with a usable GPU; the filter computes as
  2.0.0 and `lavfi.stemsplit.version` says `2.0.1`. The smoke gates run the
  2.0.1 suite, hold a default run and a `use_gpu=auto` run that land on the CPU to
  `use_gpu=0`'s bytes, and compare Spleeter with the v1.0.46 release.
- stemsplit 1.2.1: `use_gpu=auto` runs the RoFormer models on a Vulkan GPU
  when the build enables the backend, the device is a real GPU, it beats the
  CPU in a calibration and passes a self-check against the CPU's output;
  otherwise the CPU, byte for byte. The default `use_gpu=0`, every Spleeter
  output and every option's place are unchanged. The support statement ends
  `Backends enabled for use_gpu=auto: vulkan.` on Linux x86_64,
  Linux ARM64, Windows and FreeBSD and `none.` on macOS;
  the Vulkan builds define `GGML_USE_VULKAN` in whisper's Cflags, which is how
  the filter learns ggml-vulkan is linked in. New frame metadata
  `lavfi.stemsplit.device`. The smoke gates run the 1.2.1 suite, twenty clean
  exits under `use_gpu=auto` held to `use_gpu=0`'s bytes, and the suite's
  devices block on lavapipe on the Linux x86_64 job.
- keydetect 1.6.0: new `minor_profile` option, default `edma`, for the minor
  row of the key correlation; `minor_profile=shaath` restores 1.5.0's key
  decision exactly. Chords, every field and every other option are unchanged.
  beatdetect stays at 1.4.0.
- lyricsalign (#126): new audio filter for time-synced lyrics by CTC forced
  alignment, a wav2vec2 phoneme model on ggml with espeak-ng phonemes, JSON
  Lines output; espeak-ng 1.52.0 is linked statically and its `espeak-ng-data`
  ships in every platform archive. The model lives in
  nomercy-lyricsalign-models and is pinned by the test suites.
- lyricsalign 1.1.0, line starts (#130): two refinements of the onset
  walk-back, both on by default, both only ever moving a written start
  earlier. `soft_walkback` (float, default `0.1`): a line that follows
  another without a pause and begins on a vowel or a sonorant walks back to
  the onset, at most that many seconds; a line that begins on a plosive, a
  fricative or an h stays on its first phone. `unheard_island` (int, default
  `1`): a line whose first word scores below 0.01 starts on the stretch of
  sound no word claims in front of it (0.3 s or longer, after 0.3 s of
  quiet, within 2 s). `lead_in` covers both, so the JSON has no new field.
  `soft_walkback=0:unheard_island=0` writes every line as v1.0.46 did.
- lyricsalign 1.1.0, words (#131): `words[]` keeps its texts when espeak-ng
  writes two tokens as one word ("of the" is `ʌvðə` in en-us), which made
  every word of one English line in eight `text: null`. A joined word that is
  the tokens' own phones is cut into one entry per token; one that sounds
  different joined ("to be") is one entry with `"text":"to be"`; `null` is
  left for a word no token accounts for, and only for that word. Line
  `start`, `end`, `score` and `reason` are unchanged, and a line whose words
  tied before is written byte for byte as before.
- CI: the windows-aarch64 release gate runs on GitHub's hosted windows-11-arm
  runner (#76); verify-rc leaves no files behind in the Lima and FreeBSD
  guests, and fleet-health probes the Lima guest.
- **Breaking, Linux x86_64:** the `linux-x86_64` archive now uses the host's
  glibc and needs glibc 2.35 or newer (Ubuntu 22.04, Debian 12 and newer); it
  is no longer a fully static executable. It is still one archive: hardware
  acceleration (NVENC/CUDA, VAAPI, QuickSync, AMF, Vulkan) is compiled in, is
  detected at run time and is not used on a machine without it. On an older
  system the loader refuses the binary before FFmpeg starts. It is compiled
  and linked against a glibc 2.35 sysroot from Ubuntu
  22.04 instead of the 24.04 base image's 2.39, and the build rejects any
  import above GLIBC_2.35. Codecs, C++ and OpenMP stay
  static; the archive ships no `.so` files. The reason for the change: a GPU
  driver loaded into a static glibc executable gives the process two C
  runtimes, and matching the host's glibc version does not make that
  combination safe. The archive passes ELF, package and smoke gates.
  Whisper/stemsplit CPU inference passes on glibc 2.35/2.36/2.39/2.43 hosts
  (it starts and infers on Ubuntu 22.04 and Debian 12, checked by
  the new `tests/lib/glibc-hosts.sh` in CI); H.264/HEVC NVENC,
  CUDA decode and whisper Vulkan inference pass on an RTX 3070 under WSL2. FFmpeg's
  tested Vulkan upload/scale/download video path fails cleanly through Dozen;
  Linux ARM64 and FreeBSD are unchanged.
- Windows x86_64: D3D12VA is now in the build (hardware decoding for H.264,
  HEVC, AV1, VP9, MPEG-2 and VC-1, the H.264/HEVC/AV1 encoders and the
  scale/deinterlace/mestimate filters). It was silently missing: the x86_64
  toolchain's mingw-w64 11.0.1 has no `d3d12video.h`, so FFmpeg's configure
  left it out. `scripts/47-dxva.sh` now hands FFmpeg the Direct3D 12 headers
  of mingw-w64 14.0.0, pinned by digest, and enables it explicitly on both
  Windows builds. Windows ARM64 already had it.
- FreeBSD: enable Vulkan/libplacebo and ggml Vulkan for whisper/stemsplit by
  linking the FreeBSD base runtime dynamically. Codec libraries remain static,
  and no `.so` files are shipped with FFmpeg. FreeBSD 14.3 is the supported
  baseline; GPU use requires the host's Vulkan loader and driver. Enable the
  fork-and-probe guard and retain CPU fallback. Native FreeBSD GPU verification
  is still required (#125).
- HAP/APV alpha: statically link Snappy 1.3.1 and OpenAPV 1.1.3.0 across all
  platforms (`--enable-libsnappy`, `--enable-liboapv`). Backport FFmpeg's OpenAPV
  API-set 1 metadata descriptor support. Both manual suites and executable CI
  smoke jobs check three-frame alpha gradients through the native decoders.
  Ships with the next content release; no standalone release or version bump
  (#121).
- JPEG XL: statically link libjxl 0.12.0 for still and animated encoding and
  decoding (`--enable-libjxl`), including alpha. Both manual test suites and
  executable CI smoke jobs verify lossless RGBA round-trips and default encoder
  settings. Ships with the next content release; no standalone release or version
  bump (#109).
- upscale (#107): new video filter that enlarges a picture with a
  super-resolution network, on the ggml the build already carries. Three
  kinds of model: Real-ESRGAN Compact (`realesr-animevideov3`,
  `realesr-general-x4v3` with a denoise blend), RRDBNet (`RealESRGAN_x4plus`,
  `RealESRGAN_x2plus`) and AnimeSR v2, a video model that looks at the frames
  before and after and starts anew at a change of scene. The models are GGUF
  files from
  [nomercy-upscale-models](https://github.com/NoMercy-Entertainment/nomercy-upscale-models).
  - It is for converting ahead of time, not for playing live: about 0.14 s
    for a 720x576 frame on a desktop GPU with 8 GB, seconds a frame on a CPU.
  - On a Vulkan GPU the picture is the CPU's to rounding by default
    (`gpu_exact=1`); `gpu_exact=0` is ggml's faster matrix path. The switch
    is ggml's and holds for the whole ffmpeg process, so `whisper` and
    `stemsplit` in the same command take the exact path too.
  - A frame too large for the GPU is cut into smaller tiles by the filter
    itself; with the compact models and the video model that does not change
    the picture.
  - How it is built: `scripts/70-upscale.sh` takes the filter at its newest
    release from its own repository (ffmpeg-upscale, v0.1.1 at the time of
    writing), as the build takes stemsplit, and puts it into the FFmpeg
    source with the filter's own `install.sh`. From Forgejo's API only: this
    filter has no file in the sources mirror. CI resolves the tag once per
    run (`UPSCALE_TAG`).
  - What CI shows: on the platforms whose binary the runner can execute, the
    smoke test runs the released filter's own tests against the archive's
    binary, on the CPU: every model against PyTorch's pictures of the same
    frames (`tests/lib/upscale.sh`, assets pinned by digest in
    `tests/lib/upscale-assets.sh`).
  - Shown by a CI test build of 2026-12-09 (run 48232674857): the filter's
    tests pass on the CPU with the archives' binaries of linux-x86_64,
    windows-x86_64, darwin-arm64 and darwin-x86_64 (73 passed, 0 failed on
    each). On darwin-arm64 the one test that runs at the GPU default went
    through Metal: one frame of `realesr-animevideov3`, within 0.03 of
    PyTorch's picture. Not shown: more of Metal than that one frame, a GPU
    other than one desktop card (Vulkan, 8 GB), and the filter on ARM
    Windows and FreeBSD, where it is built and nothing runs it.
  - upscale 0.1.1 (2026-12-09) asks the shared layer for its Vulkan path
    instead of setting ggml's variables itself (#148). `gpu_exact=1` then
    holds whatever the order of the ggml filters in a command; where it
    still comes too late, the filter warns (`gpu_exact=1 came too late`) and
    goes on on the fast path. On a Vulkan GPU every frame carries
    `lavfi.upscale.vulkan_path`: `default`, `no_coopmat`, `no_f16` or
    `no_coopmat+no_f16`, and the log says which path it is. No option
    changed and the pictures are those of 0.1.0. The test build named above
    ran 0.1.0. Test build 48491910006 of 2026-12-10 built 0.1.1 against the
    real layer on all seven platforms, and its suite passes, 78 passed and 0
    failed, on linux-x86_64, linux-aarch64, windows-x86_64, darwin-x86_64
    and darwin-arm64. The pins of the check (`tests/lib/upscale-assets.sh`)
    are those of 0.1.1: its suite has five more tests, of a video that
    changes size, one of which needs the tool's reinit patch (#150).
  - `tools/upscale-gguf` pins PyTorch 2.13.0 with torchvision 0.28.0: 2.12.1
    has CVE-2025-3000 (GHSA-rrmf-rvhw-rf47, low). The tool's self-test passes
    with them (18 of 18), the five models byte for byte the released ones.
  - The converter is `tools/upscale-gguf`: gguf-py writes the file, every
    tensor of the weights is checked before that, and spandrel has to agree
    on what the file is where it knows the network. It makes the five
    released models byte for byte, so nothing released changes with it, and
    spandrel's own networks give the pictures the filter's tests compare
    with, to the last bit.

### v1.0.35 - May 22, 2026

#### ⬆️ FFmpeg 8.0 → 8.1.1 Upgrade

Bumped the upstream FFmpeg source from 8.0 (released 2026-04-01) to 8.1.1 (released 2026-05-04). Every custom muxer, encoder, filter, and source-tree patch continues to work unchanged on 8.1.1.

#### What Changed
- **Upstream FFmpeg**: 8.0 → 8.1.1 (`ffmpeg_version` env in `ffmpeg-base.dockerfile`)
- **Artifact filenames**: every `ffmpeg-8.0-*.tar.gz`/`ffmpeg-8.0-*.zip` path is now parameterized — the FFmpeg version is referenced via the `ffmpeg_version` env var (inherited from the base image) in `scripts/init/package.sh`, via a `FFMPEG_VERSION` build ARG in each platform dockerfile's final stage, and via a workflow-level `env.FFMPEG_VERSION` in `.github/workflows/{main,tests,release}.yml`. Future version bumps only require updating `ffmpeg_version` in `ffmpeg-base.dockerfile` plus the matching defaults in the platform dockerfiles and workflows.

#### Compatibility Verification
- **Patch anchors**: every `sed`/`awk` anchor used by `scripts/49-beatdetect.sh`, `scripts/51-vobsub-muxer.sh`, `scripts/52-ocr-subtitle-encoder.sh`, `scripts/53-sprite-sheet-muxer.sh`, `scripts/54-chapter-vtt-muxer.sh`, and `scripts/55-auto-create-dirs.sh` was verified against the actual 8.1.1 source tree. All patches were dry-run against the real 8.1.1 files and confirmed to insert the expected lines. No patch script required re-anchoring.
- **Custom C sources**: every FFmpeg API symbol used by `af_beatdetect.c`, `vobsubenc.c`, `ocr_subtitle_enc.c`, `spritevttenc.c`, and `chaptervttenc.c` was verified against 8.1.1's headers. The `FFOutputFormat`, `FFCodec`, `FFFilter`, `AVSubtitle`, and `AVSubtitleRect` structs are unchanged in the fields we use. `FFCodec` gained a new `alpha_modes:2` bitfield in 8.1, but our designated initializers are unaffected. `FFInputFormat` removed `read_play`/`read_pause` in 8.1, but we never initialize those fields. No C source change was required.
- **Pinned dependencies**: every minimum-version requirement introduced by 8.1.1's configure is already satisfied by the pinned versions in `ffmpeg-base.dockerfile` (libplacebo 7.349.0 ≥ 4.157.0; libvmaf 3.0.0 ≥ 1.5.2; libass 0.17.3 ≥ 0.13.0; libsvtav1 2.3.0 ≥ 0.8.4; libdav1d 1.5.0 ≥ 0.5.0; etc.). No dependency bump was required.
- **Tarball URL**: `https://ffmpeg.org/releases/ffmpeg-8.1.1.tar.bz2` was verified to download and extract correctly to a `ffmpeg-8.1.1/` directory matching what the base dockerfile expects.

#### Notable Upstream 8.1 Changes (Reference)
The agent's release-notes audit flagged these 8.1 deltas as potentially affecting our patches; all were checked and none required action:
- New `alpha_modes:2` bitfield in `FFCodec` (no effect — we don't initialize it).
- `FFInputFormat` swapped out `read_play`/`read_pause` for `read_set_state`/`handle_command` (no effect — we never initialize either).
- Default C++ standard bumped to C++17 (already supported by the ubuntu 24.04 + GCC 13 base image).
- New optional `--enable-cairo`, `--enable-libmpeghdec`, `--enable-libsvtjpegxs`, `--enable-libopencolorio` flags (not enabled by this build).
- Old HLS protocol handler removed (we don't reference it).
- `AVCodec.pix_fmts` formally deprecated but still present and usable (used by `spritevttenc.c` — compiles cleanly without `-Werror=deprecated-declarations`).

#### Files Touched
- `ffmpeg-base.dockerfile`: `ffmpeg_version=8.0` → `ffmpeg_version=8.1.1`
- `ffmpeg-linux-x86_64.dockerfile`, `ffmpeg-linux-aarch64.dockerfile`, `ffmpeg-windows-x86_64.dockerfile`, `ffmpeg-windows-arm64.dockerfile`, `ffmpeg-darwin-x86_64.dockerfile`, `ffmpeg-darwin-arm64.dockerfile`: final stage replaced hardcoded `ffmpeg-8.0-…` strings with `ARG FFMPEG_VERSION=8.1.1` + `ENV FFMPEG_VERSION` + `${FFMPEG_VERSION}` interpolation in `COPY` and `CMD`.
- `scripts/init/package.sh`: hardcoded `8.0` replaced with `${ffmpeg_version}` (inherited from base image env), with a guard that fails fast if the env var is unset.
- `.github/workflows/main.yml`, `.github/workflows/tests.yml`, `.github/workflows/release.yml`: added workflow-level `env.FFMPEG_VERSION: "8.1.1"`; replaced every `ffmpeg-8.0-…` literal with the env var (via `$FFMPEG_VERSION` in bash blocks and `${{ env.FFMPEG_VERSION }}` / `format()` in GHA expressions).

---

### v1.0.34 - April 13, 2026

#### 🖼️ Added Sprite Sheet Muxer with WebVTT Timeline

**New Feature: Sprite Sheet + WebVTT Muxer (`spritevtt`)**

Added a custom FFmpeg muxer that generates tiled sprite sheet images (PNG or WebP) with companion WebVTT files mapping timestamps to sprite regions using the W3C Media Fragments `#xywh=` standard. This replaces the C# sprite generation pipeline with a single FFmpeg command.

#### What's New
- **Sprite Sheet Generation**: Assembles video thumbnails into a single tiled grid image
- **WebVTT Companion**: Automatically generates a `.vtt` file with `#xywh=` fragment identifiers for each thumbnail region
- **Auto Square Grid**: When `sprite_columns` is 0 (default), calculates the optimal square grid layout via `ceil(sqrt(n))`
- **Dimension Validation**: Validates sprite sheet dimensions against WebP maximum (16383x16383), with clear error messages suggesting alternatives
- **PNG & WebP Support**: Output format determined by file extension — `.png` for PNG, `.webp` for WebP
- **Pixel Format Conversion**: Automatic conversion via swscale when input pixel format doesn't match encoder requirements

#### Technical Details
- Implementation: `scripts/includes/spritevttenc.c`
- Build script: `scripts/53-sprite-sheet-muxer.sh`
- Output: Single sprite sheet image + companion `.vtt` file with W3C Media Fragments `#xywh=` cue payloads
- Frame buffering: All frames held in memory until `write_trailer`, where the grid is assembled and encoded
- Cross-format: Handles planar (YUV420P) and packed (RGB24) pixel formats correctly via `av_pix_fmt_desc_get()`

#### Use Case
This feature enables the NoMercy MediaServer to generate video player seek preview thumbnails (timeline hover previews) entirely within FFmpeg, replacing the previous multi-step C# pipeline. The VTT file is directly consumable by HTML5 video players and the NoMercy video player.

#### Options

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `sprite_columns` | int | 0 (auto) | Number of columns in the sprite grid. 0 = auto square grid |
| `vtt_filename` | string | null | Override the companion VTT filename |
| `relative_path` | bool | true | Use relative filename in VTT cues |

#### Usage Examples
```bash
# Generate sprite sheet from video (one thumbnail every 5 seconds, 160x90)
ffmpeg -i input.mp4 -vf "fps=1/5,scale=160:90" -f spritevtt out.webp
# Produces: out.webp + out.vtt

# PNG output with custom column count
ffmpeg -i input.mp4 -vf "fps=1/10,scale=160:90" -f spritevtt -sprite_columns 10 out.png

# Custom VTT filename
ffmpeg -i input.mp4 -vf "fps=1/5,scale=160:90" -f spritevtt -vtt_filename thumbnails.vtt out.webp
```

#### Example VTT Output
```
WEBVTT

00:00:00.000 --> 00:00:05.000
out.webp#xywh=0,0,160,90

00:00:05.000 --> 00:00:10.000
out.webp#xywh=160,0,160,90

00:00:10.000 --> 00:00:15.000
out.webp#xywh=320,0,160,90

---

### v1.0.31 - April 13, 2026

#### 🔤 Added OCR Subtitle Encoder

**New Feature: Bitmap-to-Text Subtitle Conversion via Tesseract OCR**

Added a custom `ocr_subtitle` encoder that converts bitmap subtitles (DVD/Blu-ray) to text subtitles (WebVTT, SRT) entirely within FFmpeg, eliminating the need for external OCR processing pipelines.

#### What's New
- **OCR Subtitle Encoder**: Converts `dvd_subtitle` and `hdmv_pgs_subtitle` bitmap streams to text using Tesseract OCR
- **Luminance-Weighted Conversion**: Smart grayscale preprocessing that separates bright text from dark outlines for optimal OCR accuracy
- **3x Upscaling**: Nearest-neighbor upscale before OCR for better character and line detection (configurable via `-ocr_scale`)
- **Music Note Fixups**: Optional post-processing (`-ocr_fixups 1`) that corrects common Tesseract misreads of ♪ symbols
- **Language Support**: Auto-detects language from input stream metadata, falls back to English, overridable via `-ocr_language`
- **Cross-Platform**: Available on all supported platforms (Linux x86_64/aarch64, Windows x86_64, macOS x86_64/ARM64)

#### Technical Details
- Encoder implementation: `libavcodec/ocr_subtitle_enc.c`
- Build script: `scripts/52-ocr-subtitle-encoder.sh`
- Codec ID: `AV_CODEC_ID_WEBVTT` (compatible with WebVTT and SRT muxers)
- Dependency: libtesseract (already in build via `--enable-libtesseract`)
- Patched `ffmpeg_mux_init.c` to allow bitmap→text subtitle transcoding

#### Use Case
This feature enables the NoMercy MediaServer to:
- Convert DVD/Blu-ray bitmap subtitles to searchable text formats
- Replace the fragile C# OCR parsing pipeline with a single FFmpeg command
- Support any Tesseract language for international subtitle conversion
- Produce WebVTT files directly consumable by the web video player

#### Usage Example
```bash
# DVD subtitle → WebVTT (explicit encoder)
ffmpeg -i movie.mkv -map 0:s:0 -c:s ocr_subtitle output.vtt

# With French language
ffmpeg -i movie.mkv -map 0:s:0 -c:s ocr_subtitle -ocr_language fra output.vtt

# With music note fixups enabled
ffmpeg -i movie.mkv -map 0:s:0 -c:s ocr_subtitle -ocr_fixups 1 output.vtt

# Custom tessdata path and scale factor
ffmpeg -i movie.mkv -map 0:s:0 -c:s ocr_subtitle -datapath /path/to/tessdata -ocr_scale 4 output.vtt
```

#### Encoder Options
| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `ocr_language` | string | `eng` | Tesseract OCR language |
| `datapath` | string | *(env)* | Path to tessdata directory (falls back to `TESSDATA_PREFIX`) |
| `ocr_fixups` | bool | `false` | Fix common OCR misreads (♪ music notes) |
| `ocr_scale` | int | `3` | Upscale factor for bitmap before OCR (1-8) |

---

### v1.0.30 - April 12, 2026

#### 📀 Added VOBsub Muxer

**New Feature: DVD Subtitle Extraction to .sub + .idx Pairs**

Added a custom VOBsub muxer that enables FFmpeg to write proper VobSub (.sub + .idx) file pairs when extracting DVD bitmap subtitles, preserving the original bitmap data without re-encoding.

#### What's New
- **VOBsub Muxer**: Writes MPEG-2 PS packets to `.sub` and a VobSub v7 text index to `.idx`
- **Palette Preservation**: Extracts and writes the DVD subtitle color palette to the index file
- **Language Support**: Carries language metadata from the source stream to the index file
- **Normalized Timestamps**: Proper timestamp handling for accurate subtitle timing
- **Cross-Platform**: Available on all supported platforms (Linux x86_64/aarch64, Windows x86_64, macOS x86_64/ARM64)

#### Technical Details
- Muxer implementation: `libavformat/vobsubenc.c`
- Build script: `scripts/51-vobsub-muxer.sh`
- Output: paired `.idx` (text index) + `.sub` (MPEG-2 PS bitmap data)
- Copy codec support: no re-encoding needed, preserves original bitmap data

#### Use Case
This feature enables the NoMercy MediaServer to:
- Extract DVD subtitle streams as standalone VobSub files
- Preserve original bitmap subtitle quality without transcoding
- Support downstream OCR or subtitle editing workflows
- Maintain compatibility with media players that expect VobSub format

#### Usage Example
```bash
# Extract DVD subtitles to VobSub pair
ffmpeg -i movie.mkv -map 0:s:0 -c:s copy output.idx
# produces output.idx (text index) + output.sub (bitmap data)

---

### v1.0.32 - April 13, 2026

#### 📑 Added Chapter VTT Muxer

**New Feature: Direct Chapter-to-WebVTT Output**

Added a custom `chapters_vtt` muxer that reads chapter metadata from input containers (MKV, MP4, etc.) and writes a standard WebVTT chapter file. This eliminates the need for ffprobe JSON parsing when extracting chapter information.

#### What's New
- **Chapter Extraction**: Reads chapter metadata directly from any container format FFmpeg supports
- **WebVTT Output**: Produces spec-compliant WebVTT chapter files with proper timestamp formatting
- **No Stream Mapping**: Works with `-f chapters_vtt` alone — no `-map` flags needed (AVFMT_NOSTREAMS)
- **Graceful Fallback**: Uses "Chapter N" titles when chapters have no title metadata
- **Cross-Platform**: Available on all supported platforms (Linux x86_64/aarch64, Windows x86_64/arm64, macOS x86_64/ARM64)

#### Technical Details
- Implementation: `libavformat/chaptervttenc.c`
- Build script: `scripts/54-chapter-vtt-muxer.sh`
- FFmpeg flags: `AVFMT_NOSTREAMS | AVFMT_NOTIMESTAMPS`
- Symbol: `ff_chapters_vtt_muxer`
- Registration: injected into `allformats.c` and `Makefile` at build time

#### Use Case
This feature enhances the NoMercy MediaServer's ability to:
- Extract chapter markers from MKV and MP4 files into WebVTT for the video player
- Provide chapter navigation in the web and native clients
- Replace multi-step ffprobe JSON pipelines with a single FFmpeg command

#### Usage Examples
```bash
# Extract chapters from an MKV to a WebVTT file
ffmpeg -i input.mkv -f chapters_vtt chapters.vtt

# Pipe chapter output to stdout
ffmpeg -i input.mp4 -f chapters_vtt pipe:1

# Verify the muxer is available
ffmpeg -hide_banner -muxers | grep chapters_vtt
```

#### Example Output
```
WEBVTT

00:00:00.000 --> 00:05:23.456
Introduction

00:05:23.456 --> 00:15:47.890
Act One

00:15:47.890 --> 00:45:12.345
Act Two

---

### v1.0.33 - April 13, 2026

#### 📁 Added Auto-Create Output Directories

**Problem**: When writing output files to paths with subdirectories that don't exist yet, FFmpeg fails with "No such file or directory". Users had to manually run `mkdir -p` before every FFmpeg command targeting nested output paths.

#### What's New
- **Automatic Directory Creation**: FFmpeg now creates parent directories automatically when writing output files
- **Cross-Platform**: Works on Linux, Windows (MinGW), and macOS with proper path separator handling
- **Protocol-Aware**: Skips URL-based paths (http://, rtmp://, etc.) — only creates directories for local file paths
- **Write-Only**: Only triggers for output files (AVIO_FLAG_WRITE), never for input paths
- **Silent Fallback**: If directory creation fails (permissions, etc.), the original FFmpeg error is preserved

#### Technical Details
- Patched file: `libavformat/aviobuf.c` (avio_open2 function)
- Build script: `scripts/55-auto-create-dirs.sh`
- Uses FFmpeg memory allocators (av_strndup/av_free)
- Handles both `/` and `\` path separators

#### Use Case
This feature is essential for the NoMercy MediaServer's encoding pipeline:
- HLS output with segment subdirectories (`output/stream_0/segment_%03d.ts`)
- Organized transcoding output trees (`output/1080p/video.mp4`)
- Batch processing with structured output paths
- Any workflow where output paths include directories that may not exist yet

#### Usage Examples
```bash
# Before: required manual mkdir
mkdir -p /output/hls/stream_0
ffmpeg -i input.mp4 -c copy /output/hls/stream_0/segment_%03d.ts

# After: just works
ffmpeg -i input.mp4 -c copy /output/hls/stream_0/segment_%03d.ts

# Nested output paths work automatically
ffmpeg -i input.mp4 -c:v libx264 /videos/2026/04/encoded/output.mp4

# Network URLs are unaffected
ffmpeg -i input.mp4 -f flv rtmp://server/live/stream
```

---

### v1.0.29 - December 27, 2025

#### 📺 Added Teletext & Closed Caption Support

**New Library: libzvbi v0.2.44**

Added libzvbi (Vertical Blanking Interval) library support to FFmpeg, enabling comprehensive teletext and closed caption decoding capabilities.

#### What's New
- **VBI Decoding**: Full support for VBI data capture and decoding
- **Teletext Support**: Decode teletext subtitles and data from broadcast streams
- **Closed Caption**: Enhanced closed caption extraction and processing
- **Cross-Platform**: Available on all supported platforms (Linux x86_64/aarch64, Windows x86_64, macOS x86_64/ARM64)

#### Technical Details
- Library version: zvbi 0.2.44
- Build script: `scripts/49-libzvbi.sh`
- Source: https://github.com/zapping-vbi/zvbi
- Static linking for optimal performance
- Integrated with FFmpeg's subtitle and data stream handling

#### Use Case
This feature enhances the NoMercy MediaServer's ability to:
- Extract teletext subtitles from broadcast recordings
- Process closed captions from various video sources
- Support legacy broadcast content with embedded VBI data
- Enable accessibility features through subtitle extraction
- Decode ancillary data from video streams

#### Usage Example
```bash
# Extract teletext subtitles
ffmpeg -i input.ts -map 0:v -map 0:d:0 -c:s dvb_teletext output.mkv

# Decode VBI data to subtitles
ffmpeg -i broadcast.mpg -filter_complex "readeia608" -map 0:s output.srt
```

#### Benefits
- **Accessibility**: Better support for subtitles and closed captions
- **Archival**: Preserve teletext data from broadcast recordings
- **Compatibility**: Handle legacy video formats with embedded VBI data
- **Metadata**: Extract additional program information from teletext streams

---

### v1.0.28 - November 4, 2025

#### 🎵 Added BPM Detection & Calculator

**New Feature: Beat Detection Audio Filter**

Added a custom `beatdetect` audio filter to FFmpeg that provides real-time BPM (Beats Per Minute) detection and calculation for audio streams.

#### What's New
- **Custom Audio Filter**: Integrated `af_beatdetect` filter for beat/tempo detection
- **Cross-Platform Support**: Available on all supported platforms (Linux x86_64/aarch64, Windows x86_64, macOS x86_64/ARM64)
- **Real-Time Analysis**: Analyzes audio streams to detect beats and calculate BPM
- **Seamless Integration**: Built directly into FFmpeg's filter chain

#### Technical Details
- Filter implementation: `libavfilter/af_beatdetect.c`
- Build script: `scripts/49-beatdetect.sh`
- Automatic registration in FFmpeg's filter system
- Compatible with all audio codecs and formats

#### Use Case
This feature is designed to enhance the NoMercy MediaServer's ability to:
- Analyze music tracks for tempo information
- Support music library organization by BPM
- Enable beat-synchronized media processing
- Provide metadata enrichment for audio content

#### Usage Example
```bash
# Basic usage - analyze BPM
ffmpeg -i input.mp3 -af beatdetect -f null -

# Capture BPM output from stderr
ffmpeg -i input.mp3 -af beatdetect -f null - 2>&1 | grep "lavfi.beatdetect.bpm"
```

#### Example Output
```
lavfi.beatdetect.bpm=128.50
```

The filter outputs the detected BPM in the format `lavfi.beatdetect.bpm=XXX.XX` which can be easily parsed from the stderr stream. The BPM value is calculated using onset detection, autocorrelation analysis, and comb filtering for accurate tempo detection across a wide range of music genres.

---

## Previous Releases

<!-- Add older version updates below -->

---

## Build Information

**Build System**: Docker-based modular compilation  
**CI/CD**: GitHub Actions with automated testing  
**Quality Assurance**: Security scanning and cross-platform validation  

For complete build documentation, see [README.md](README.md)
