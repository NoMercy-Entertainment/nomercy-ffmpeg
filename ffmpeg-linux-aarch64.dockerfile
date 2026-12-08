# Create an Aarch64 ffmpeg build
# CI pins this to the base built in the same run (BASE_TAG=<commit sha>);
# local/compose builds use the default "latest". See .github/workflows.
ARG BASE_TAG=latest

# glibc 2.35 for the cross toolchain. The Linux aarch64 build links the host's
# glibc dynamically, as the Linux x86_64 build does, so that the C runtime is
# the machine's own: it gets its fixes from the machine's distribution, and
# GPU drivers load into the one C runtime the process already has. Until
# v1.0.50 glibc was linked in statically from Ubuntu 24.04's cross package
# (libc6-dev-arm64-cross 2.39-0ubuntu8cross1), which Ubuntu builds once and
# never updates: every release carried the glibc faults fixed since, 22 CVEs
# by November 2026.
#
# The glibc a program is linked against is the oldest one it can start on.
# The base image is Ubuntu 24.04 (glibc 2.39), which would shut out Ubuntu
# 22.04 and Debian 12; linking against Ubuntu 22.04's cross glibc instead
# gives a 2.35 floor, the same as linux-x86_64. This stage collects the files
# of the two glibc cross packages of 22.04, at the paths they are installed
# to; scripts/includes/glibc235_aarch64_setup.sh puts them in place of the
# 24.04 ones below. The kernel headers are not taken: the build keeps the
# 6.8 headers of the base image. The image is pinned by digest; the cross
# glibc package of 22.04 has one version (2.35-0ubuntu1cross3).
FROM ubuntu:22.04@sha256:b000e69a50ff940390233025e7a337fb8469b509e2334fa4d018ac30f3e18cdb AS glibc235-sysroot
RUN apt-get update >/dev/null 2>&1 \
    && apt-get install -y --no-install-recommends libc6-dev-arm64-cross >/dev/null 2>&1 \
    && mkdir -p /sysroot \
    && dpkg -L libc6-arm64-cross libc6-dev-arm64-cross | grep '^/usr/aarch64-linux-gnu/' \
       | while IFS= read -r path; do if [ -L "$path" ] || [ -f "$path" ]; then echo "$path"; fi; done \
       | tar -C / -cf - -T - | tar -C /sysroot -xf - \
    && test "$(sed -n 's/^#define[[:space:]]*__GLIBC_MINOR__[[:space:]]*//p' /sysroot/usr/aarch64-linux-gnu/include/features.h)" = 35 \
    && test -f /sysroot/usr/aarch64-linux-gnu/lib/libc.so.6

FROM nomercyentertainment/ffmpeg-base:${BASE_TAG} AS linux

LABEL maintainer="Phillippe Pelzer"
LABEL version="1.0.1"
LABEL description="FFmpeg for Linux Aarch64"

ENV DEBIAN_FRONTEND=noninteractive \
    NVIDIA_VISIBLE_DEVICES=all \
    NVIDIA_DRIVER_CAPABILITIES=compute,utility,video

# Update and install dependencies
RUN echo "------------------------------------------------------" \
    && echo "        _   _       __  __                      " \
    && echo "       | \ | | ___ |  \/  | ___ _ __ ___ _   _  " \
    && echo "       |  \| |/ _ \| |\/| |/ _ \ '__/ __| | | | " \
    && echo "       | |\  | (_) | |  | |  __/ | | (__| |_| | " \
    && echo "       |_| \_|\___/|_|  |_|\___|_|  \___|\__, | " \
    && echo "         _____ _____ __  __ ____  _____ _|___/  " \
    && echo "        |  ___|  ___|  \/  |  _ \| ____/ ___|   " \
    && echo "        | |_  | |_  | |\/| | |_) |  _|| |  _    " \
    && echo "        |  _| |  _| | |  | |  __/| |__| |_| |   " \
    && echo "        |_|   |_|   |_|  |_|_|   |_____\____|   " \
    && echo "" \
    && echo "------------------------------------------------------" \
    && echo "📦 Start FFmpeg for Linux aarch64 build" \
    && echo "------------------------------------------------------" \
    && echo "🔧 Start downloading and installing dependencies" \
    && echo "------------------------------------------------------"\
    && echo "🔄 Checking for updates" \
    && apt-get update >/dev/null 2>&1 \
    && echo "✅ Updating completed successfully" \
    && echo "------------------------------------------------------" \
    && echo "🔧 Installing dependencies" \
    && apt-get install -y --no-install-recommends \
    gcc-aarch64-linux-gnu g++-aarch64-linux-gnu libgit2-dev openjdk-11-jdk ant >/dev/null 2>&1 \
    && apt-get autoremove -y >/dev/null 2>&1 && apt-get autoclean -y >/dev/null 2>&1 && apt-get clean -y >/dev/null 2>&1 \
    && rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/* \
    && echo "✅ Installations completed successfully" \
    && echo "------------------------------------------------------"

# Install Rust and Cargo
RUN echo "------------------------------------------------------" \
    && echo "🔄 Start installing Rust and Cargo" \
    && rustup target add aarch64-unknown-linux-gnu >/dev/null 2>&1 \
    && cargo install cargo-c >/dev/null 2>&1 \
    && echo "✅ Installations completed successfully" \
    && echo "------------------------------------------------------"

RUN cd /build

# Set environment variables for building ffmpeg
ARG BUILD_JOBS=
ENV BUILD_JOBS=${BUILD_JOBS}
ENV TARGET_OS=linux
ENV PREFIX=/ffmpeg_build/aarch64
ENV ARCH=aarch64
ENV CROSS_PREFIX=${ARCH}-linux-gnu-
ENV CC=${CROSS_PREFIX}gcc
ENV CXX=${CROSS_PREFIX}g++
ENV LD=${CROSS_PREFIX}ld
ENV AR=${CROSS_PREFIX}gcc-ar
ENV RANLIB=${CROSS_PREFIX}gcc-ranlib
ENV STRIP=${CROSS_PREFIX}strip
ENV NM=${CROSS_PREFIX}gcc-nm
# ENV WINDRES=${CROSS_PREFIX}windres
# ENV DLLTOOL=${CROSS_PREFIX}dlltool
ENV STAGE_CFLAGS="-fvisibility=hidden -fno-semantic-interposition" 
ENV STAGE_CXXFLAGS="-fvisibility=hidden -fno-semantic-interposition"
ENV PKG_CONFIG=pkg-config
ENV PKG_CONFIG_PATH=${PREFIX}/lib/pkgconfig
ENV PATH="${PREFIX}/bin:${PATH}"
ENV CFLAGS="-static-libgcc -static-libstdc++ -I${PREFIX}/include -O2 -pipe -fPIC -DPIC -D_FORTIFY_SOURCE=2 -fstack-protector-strong -fstack-clash-protection -pthread"
ENV CXXFLAGS="-static-libgcc -static-libstdc++ -I${PREFIX}/include -O2 -pipe -fPIC -DPIC -D_FORTIFY_SOURCE=2 -fstack-protector-strong -fstack-clash-protection -pthread"
ENV LDFLAGS="-static-libgcc -static-libstdc++ -L${PREFIX}/lib -O2 -pipe -fstack-protector-strong -fstack-clash-protection -Wl,-z,relro,-z,now -pthread -lm"

# Create the build directory
RUN mkdir -p ${PREFIX}

# Create Meson cross file for aarch64
RUN echo "[binaries]" > /build/cross_file.txt && \
    echo "c = '${CC}'" >> /build/cross_file.txt && \
    echo "cpp = '${CXX}'" >> /build/cross_file.txt && \
    echo "ld = '${LD}'" >> /build/cross_file.txt && \
    echo "ar = '${AR}'" >> /build/cross_file.txt && \
    echo "ranlib = '${RANLIB}'" >> /build/cross_file.txt && \
    echo "strip = '${STRIP}'" >> /build/cross_file.txt && \
    echo "pkgconfig = '${PKG_CONFIG}'" >> /build/cross_file.txt && \
    echo "pkg-config = '${PKG_CONFIG}'" >> /build/cross_file.txt && \
    echo "" >> /build/cross_file.txt && \
    echo "[host_machine]" >> /build/cross_file.txt && \
    echo "system = 'linux'" >> /build/cross_file.txt && \
    echo "cpu_family = '${ARCH}'" >> /build/cross_file.txt && \
    echo "cpu = '${ARCH}'" >> /build/cross_file.txt && \
    echo "endian = 'little'" >> /build/cross_file.txt

ENV CMAKE_COMMON_ARG="-DCMAKE_INSTALL_PREFIX=${PREFIX} -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=${ARCH} -DCMAKE_C_COMPILER=${CC} -DCMAKE_CXX_COMPILER=${CXX} -DENABLE_SHARED=OFF -DBUILD_SHARED_LIBS=OFF -DCMAKE_BUILD_TYPE=Release"

# Create the build directory
RUN mkdir -p ${PREFIX}

ENV FFMPEG_ENABLES="" \
    FFMPEG_CFLAGS="" \
    FFMPEG_LDFLAGS="" \
    FFMPEG_EXTRA_LIBFLAGS=""

# Copy the build scripts
COPY ./scripts /scripts

# Convert Windows line endings to Unix line endings
RUN find /scripts -type f -name "*.sh" -exec sed -i 's/\r$//' {} +

# Compile and link everything against glibc 2.35. The script replaces the
# cross toolchain's glibc 2.39 with the files collected above, adds the
# symbols gcc 13's static runtimes need to libc_nonshared.a, and proves with
# a C++/OpenMP probe that a program links and imports nothing above
# GLIBC_2.35, before the first dependency builds.
COPY --from=glibc235-sysroot /sysroot /opt/glibc235
RUN chmod +x /scripts/includes/glibc235_aarch64_setup.sh \
    && /scripts/includes/glibc235_aarch64_setup.sh /opt/glibc235

# Which release of our own filters to build, and which omnidrive ref. CI
# resolves them once per run (detect-changes) and passes the same values to
# every platform. They sit right before init.sh on purpose: a changed value
# reruns it, an unchanged one keeps the cache. Before, a new filter release
# with nothing changed in scripts/ replayed the old download from the cache
# of the last published image. Empty, as in a local build, means the
# scripts resolve the newest themselves.
ARG BEATDETECT_TAG=
ARG KEYDETECT_TAG=
ARG STEMSPLIT_TAG=
ARG UPSCALE_TAG=
ARG OMNIDRIVE_REF=

# Initialize the build
RUN touch /build/enable.txt /build/cflags.txt /build/ldflags.txt /build/extra_libflags.txt \
    && chmod +x /scripts/init/init.sh \
    && /scripts/init/init.sh \
    || (echo "❌ FFmpeg build failed" ; exit 1)

# Copy the dev scripts
COPY ./dev /test

# Convert Windows line endings to Unix line endings
RUN find /test -type f -name "*.sh" -exec sed -i 's/\r$//' {} +

# Run the dev scripts to build dependencies
RUN chmod +x /test/init/dev.sh \
    && /test/init/dev.sh \
    || (echo "❌ FFmpeg build failed" ; exit 1)

# ffmpeg
RUN FFMPEG_ENABLES=$(cat /build/enable.txt) export FFMPEG_ENABLES \
    && LINUX_LINK_CC="${CC}" export LINUX_LINK_CC \
    && CFLAGS="${CFLAGS} $(cat /build/cflags.txt)" export CFLAGS \
    && LDFLAGS="${LDFLAGS} $(cat /build/ldflags.txt)" export LDFLAGS \
    && FFMPEG_EXTRA_LIBFLAGS="-lpthread -lm $(cat /build/extra_libflags.txt)" export FFMPEG_EXTRA_LIBFLAGS \
    && echo "------------------------------------------------------" \
    && echo "🚧 Start building FFmpeg" \
    && echo "------------------------------------------------------" \
    && cd /build/ffmpeg \
    && chmod +x /scripts/includes/linux_link.sh \
    && echo "⚙️ Configure FFmpeg                              [1/2]" \
    && ./configure --pkg-config-flags=--static \
    --arch=${ARCH} \
    --target-os=${TARGET_OS} \
    --cross-prefix=${CROSS_PREFIX} \
    --pkg-config=pkg-config \
    --prefix=${PREFIX} \
    --enable-cross-compile \
    --disable-shared \
    --enable-ffplay \
    --enable-static \
    --enable-gpl \
    --enable-version3 \
    --enable-nonfree \
    ${FFMPEG_ENABLES} \
    --enable-filter=all \
    --enable-runtime-cpudetect \
    # The shader compiler, by path. FFmpeg 9.0 compiles its Vulkan shaders at
    # build time with the first compiler on its list that runs, and if that one
    # fails the check it disables spirv_compiler and every component that needs
    # it: 20 components -- 17 *_vulkan filters, the color_vulkan source, and the
    # ffv1_vulkan and prores_ks_vulkan encoders. v1.0.44 shipped linux-aarch64
    # without all 20. Measured on the base image, 2026-10-05:
    #   ${PREFIX}/bin/glslc is shaderc built for the TARGET, an ARM binary; it
    #     leads PATH, and only runs where the host emulates ARM.
    #   /usr/bin/glslc (Ubuntu shaderc 2023.8) rejects --target-env=vulkan1.4,
    #     which FFmpeg 9.0 asks for, so naming it disables all 20 too.
    #   /usr/bin/glslang (glslang-tools 15.1.0) passes configure's own check.
    # Naming glslang makes the result the same on every x86_64 host.
    --glslc=/usr/bin/glslang \
    # The link goes through linux_link.sh: every codec and the C++, gcc and
    # OpenMP runtimes static, glibc alone dynamic. It refuses -static.
    --ld=/scripts/includes/linux_link.sh \
    --extra-version="NoMercy-MediaServer" \
    --extra-cflags="-static-libgcc -static-libstdc++" \
    --extra-ldflags="-static-libgcc -static-libstdc++" \
    --extra-libs="${FFMPEG_EXTRA_LIBFLAGS}" >/ffmpeg_build.log 2>&1 \
    || (cat "/ffmpeg_build.log" ; echo "--- last 200 lines of ffbuild/config.log (compiler and linker errors) ---" ; tail -200 "/build/ffmpeg/ffbuild/config.log" 2>/dev/null ; echo "❌ FFmpeg build failed" ; false) \
    && echo "🛠️ Building FFmpeg                               [2/2]" \
    && make -j${BUILD_JOBS:-$(nproc)} >/ffmpeg_build.log 2>&1 || (cat "/ffmpeg_build.log" ; echo "❌ FFmpeg build failed" ; exit 1) \
    && echo "🔎 Verifying ggml CPU variants survived the link" \
    && bash /scripts/includes/verify_ggml_cpu_link.sh \
    && bash /scripts/includes/verify_linux_runtime.sh hardware \
    && make install >/dev/null 2>&1 \
    && rm -rf /build/ffmpeg \
    && echo "------------------------------------------------------" \
    && echo "✅ FFmpeg was built successfully" \
    && echo "------------------------------------------------------"

RUN chmod +x /scripts/init/package.sh && /scripts/init/package.sh \
    && tar -tzf /build/ffmpeg-*-linux-aarch64.tar.gz >/tmp/archive-files.txt \
    && ! grep -E '\.so($|[./])' /tmp/archive-files.txt

FROM alpine:latest AS final

# The archive is named after ffmpeg_version in ffmpeg-base.dockerfile
# (scripts/init/package.sh builds the name). It used to be spelled out
# here as well, so a version bump that missed this line broke the build
# at the very last step. The glob takes whatever version the build
# produced. A wildcard COPY that matches nothing still succeeds, so the
# RUN below insists on exactly one archive: none, or a stale second one
# from another version, stops the build here.
COPY --from=linux /build/ffmpeg-*-linux-aarch64.tar.gz /build/
RUN set -- /build/ffmpeg-*-linux-aarch64.tar.gz && [ "$#" -eq 1 ] && [ -f "$1" ] \
    || { echo "expected exactly one ffmpeg archive, found: $*" >&2; exit 1; }

# Take the Alpine branch's current package fixes. alpine:latest is only
# rebuilt now and then, so its zlib can lag behind a published fix (Trivy
# flagged CVE-2026-4738 on every v1.0.46 image: zlib 1.3.2-r1 while 3.24
# already shipped 1.4-r0). The upgrade keeps the image at what the branch
# has fixed on the day it is built.
#
# Only when the layer really runs. Its cache key is the alpine digest and
# the instruction, and neither changes when the branch publishes a fix, so
# a cached copy is the image of the day the layer was first built. CI
# imports the cache of the last published image: the v1.0.50-rc images were
# built with this layer replayed ("CACHED" in the build log) and carried
# OpenSSL 3.5.9-r0 while 3.24 already had 3.5.9-r1, five CVEs on every
# image. ALPINE_REFRESH is in the layer's cache key because the RUN names
# it; CI passes a value that differs for every run, so the upgrade runs
# again each time. A local build has to pass its own (any new value), or it
# gets the layer it built before.
#
# After the archive, not before it. This layer is new on every CI run. Under
# the COPY it gave the COPY a new parent each time, so the COPY's record in
# the cache CI imports from the published image never matched, and BuildKit
# rebuilt the whole build stage on every runner without a local copy of it:
# the v1.0.50 release run compiled all seven platforms again, 2.5 to 3.5
# hours each, where the v1.0.49 run replayed them in 3 minutes. With the
# archive first, its layer is replayed from that cache and only this one runs.
ARG ALPINE_REFRESH=local
RUN echo "alpine packages as of build ${ALPINE_REFRESH}" && apk upgrade --no-cache

CMD ["sh", "-c", "cp /build/ffmpeg-*-linux-aarch64.tar.gz /output"]
