#!/bin/bash
# Give the Linux aarch64 cross toolchain glibc 2.35 to compile and link against.
#
# The Linux aarch64 build links the host's glibc dynamically, as the Linux
# x86_64 build does, so the glibc it is compiled and linked against is the
# oldest one it can start on. The base image is Ubuntu 24.04, whose cross
# glibc (libc6-dev-arm64-cross) is 2.39; the tree in /opt/glibc235 holds the
# same two packages from Ubuntu 22.04 (ffmpeg-linux-aarch64.dockerfile, stage
# glibc235-sysroot), glibc 2.35, which gives the archive a 2.35 floor: Ubuntu
# 22.04, Debian 12 and everything newer.
#
# Until v1.0.50 this build linked glibc statically, from that 2.39 cross
# package. Ubuntu never updates it (it is built once from glibc
# 2.39-0ubuntu8, while the native package went on to 8.12), so every release
# carried the glibc faults fixed since inside the binary, 22 CVEs by November
# 2026, with no version to move to. A dynamic glibc is the machine's own, and
# gets its fixes from the machine's distribution.
#
# Not the x86_64 way (glibc235_sysroot_setup.sh: --sysroot wrappers). A cross
# gcc reads its target's headers and libraries from its own directory,
# /usr/aarch64-linux-gnu, and searches that directory's headers before a
# sysroot's. So the glibc files in that directory are replaced: the 24.04
# packages' files are removed by their dpkg file lists and the 22.04 files
# are copied in at the same paths. Nothing else changes, no wrapper and no
# flag: the kernel headers (linux-libc-dev-arm64-cross, 6.8) and gcc's own
# runtimes stay as they are.
#
# gcc 13's static libstdc++.a and libgomp.a were compiled on 24.04 and name
# symbols glibc 2.35 does not have (__isoc23_strtol/strtoul/strtoull and
# arc4random). glibc235_compat.c supplies them; it is appended to
# libc_nonshared.a, the archive glibc's libc.so linker script pulls into every
# link, so every C++ or OpenMP program in the build links without a flag in
# any script.
#
# The probes below link only. A program built here is an ARM program and
# the build machine is x86_64: where it runs (a machine that emulates ARM) it
# would prove nothing the ELF checks do not, and CI could not repeat it.
#
# Usage: glibc235_aarch64_setup.sh [TREE]   (default /opt/glibc235)
set -euo pipefail

tree=${1:-/opt/glibc235}
triple=aarch64-linux-gnu
tooldir=/usr/${triple}
gccdir=/usr/lib/gcc-cross/${triple}/13
here=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT

die() { echo "glibc235 aarch64: $*" >&2; exit 1; }
glibc_minor() { sed -n 's/^#define[[:space:]]*__GLIBC_MINOR__[[:space:]]*//p' "$1/include/features.h"; }

[[ -x /usr/bin/${triple}-gcc-13 ]] || die "/usr/bin/${triple}-gcc-13 is missing; the cross toolchain changed"
[[ -f ${gccdir}/libstdc++.a && -f ${gccdir}/libgomp.a ]] || die "no static C++/OpenMP runtime in ${gccdir}"
[[ -f ${tree}${tooldir}/include/features.h ]] || die "no glibc headers under ${tree}${tooldir}"
[[ -f ${tree}${tooldir}/lib/libc.so && -f ${tree}${tooldir}/lib/libc_nonshared.a ]] \
    || die "no glibc libraries under ${tree}${tooldir}/lib"
[[ $(glibc_minor "${tree}${tooldir}") == 35 ]] || die "the tree is glibc 2.$(glibc_minor "${tree}${tooldir}"), expected 2.35"

# 1. Replace the cross glibc. Only files and links the two packages own, and
#    only under the cross directory; a second run finds 2.35 there and skips.
if [[ $(glibc_minor "${tooldir}") != 35 ]]; then
    removed=0
    for package in libc6-arm64-cross libc6-dev-arm64-cross; do
        dpkg -s "${package}" >/dev/null 2>&1 || die "package ${package} is not installed; the cross toolchain changed"
        while IFS= read -r path; do
            [[ ${path} == "${tooldir}"/* ]] || continue
            if [[ -L ${path} || -f ${path} ]]; then
                rm -f "${path}"
                removed=$((removed + 1))
            fi
        done < <(dpkg -L "${package}")
    done
    [[ ${removed} -gt 100 ]] || die "only ${removed} files of the 24.04 cross glibc were found to replace"
    cp -a "${tree}${tooldir}/." "${tooldir}/"
    echo "glibc235 aarch64: replaced ${removed} files of the 24.04 cross glibc in ${tooldir}"
fi
[[ $(glibc_minor "${tooldir}") == 35 ]] || die "${tooldir} is glibc 2.$(glibc_minor "${tooldir}") after the replacement"
if leftover=$(grep -rl 'GLIBC_2\.3[6-9]\|GLIBC_2\.[4-9][0-9]' "${tooldir}/lib"/libc.so.6 "${tooldir}/lib"/libm.so.6 2>/dev/null) && [[ -n ${leftover} ]]; then
    die "a glibc library newer than 2.35 is still in ${tooldir}/lib: ${leftover}"
fi

# 2. The toolchain symbols, into libc_nonshared.a. `ar r` replaces an existing
#    member, so rerunning this script is harmless.
"${triple}-gcc" -O2 -fPIC -Wall -Wextra -Werror \
    -c "${here}/glibc235_compat.c" -o "${work}/glibc235_compat.o"
"${triple}-ar" rcs "${tooldir}/lib/libc_nonshared.a" "${work}/glibc235_compat.o"

# 3. Every C++ and OpenMP runtime in this build is static (-static-libstdc++
#    and -static-libgcc sit in CFLAGS/LDFLAGS, and the final link wrapper
#    supplies them itself). A link that asks for them by a plain -lstdc++ or
#    -lgomp, as rustc does for a crate with a C++ dependency, would find the
#    shared libraries of the 24.04 cross packages, which need glibc symbols
#    2.35 does not have. gcc's own directory is searched first and holds the
#    libstdc++.so and libgomp.so names as links to those; these linker scripts
#    take their place and turn the request into the static archive, whose
#    missing names step 2 supplies.
for runtime in libstdc++ libgomp; do
    rm -f "${gccdir}/${runtime}.so"
    {
        echo "/* glibc 2.35: the C++ and OpenMP runtimes are static in this build; see glibc235_aarch64_setup.sh */"
        echo "INPUT(-l:${runtime}.a)"
    } > "${gccdir}/${runtime}.so"
done

# 4. Prove it, before the first dependency builds. The probe exercises what
#    the real link exercises: C++ exceptions and strings (libstdc++.a's
#    eh_alloc.o and the strtoul it parses GLIBCXX_TUNABLES with),
#    std::random_device (arc4random), OpenMP (libgomp.a's env parsing),
#    threads, and libm's fmod, whose symbol version changed in glibc 2.38.
cat > "${work}/probe.cpp" <<'EOF'
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <random>
#include <string>
#include <thread>
extern "C" int omp_get_max_threads(void);
int main(int, char **argv)
{
    std::thread t([] { std::puts("thread ok"); });
    t.join();
    std::random_device rd;
    unsigned r = rd();
    try {
        throw std::stoi(std::string("7"));
    } catch (int v) {
        std::printf("probe ok %d %ld %d %.1f %u\n", v, std::strtol(argv[0], nullptr, 10),
                    omp_get_max_threads(), std::fmod(7.5, 2.0), r & 0u);
    }
    return 0;
}
EOF
# The same shape as the final link: static C++, gcc and OpenMP runtimes,
# dynamic glibc base only. -Wl,-t prints every file the linker opened.
"${triple}-g++" -O2 -fopenmp -static-libgcc -static-libstdc++ "${work}/probe.cpp" -o "${work}/probe" \
    -Wl,-Bstatic -lgomp -Wl,-Bdynamic -lm -Wl,-t > "${work}/probe.trace" 2>&1 \
    || { cat "${work}/probe.trace"; die "the probe does not link"; }

# A plain shared request for the C++ and OpenMP runtimes must resolve to the
# archives.
cat > "${work}/dyn.c" <<'EOF'
#include <stdio.h>
#include <stdlib.h>
int main(int argc, char **argv)
{
    printf("dyn ok %ld\n", strtol(argv[0], NULL, 10) + argc);
    return 0;
}
EOF
"${triple}-gcc" -O2 -c "${work}/dyn.c" -o "${work}/dyn.o"
"${triple}-gcc" "${work}/dyn.o" -o "${work}/dyn" \
    -Wl,--as-needed -Wl,-Bdynamic -lstdc++ -lgomp -lc -Wl,--no-allow-shlib-undefined \
    || die "a shared -lstdc++/-lgomp request does not link"
if "${triple}-readelf" -d "${work}/dyn" | grep -qE 'libstdc|libgomp'; then
    die "a shared -lstdc++/-lgomp request still took the shared runtime"
fi

# Headers: <features.h> must be the cross directory's, and say 2.35.
features=$(echo '#include <features.h>' | "${triple}-gcc" -E -M -x c - | tr ' ' '\n' | grep -m1 'features\.h$')
[[ $(readlink -f "${features}") == "${tooldir}"/* ]] || die "headers come from ${features}, not ${tooldir}"
seen=$(printf '#include <features.h>\n__GLIBC__ __GLIBC_MINOR__\n' | "${triple}-gcc" -E -P -x c - | tail -1)
[[ ${seen} == "2 35" ]] || die "the compiler sees glibc ${seen}, expected 2 35"

# Libraries: every glibc file the linker opened must be the cross directory's.
# libm is opened by its link name here (libm.so is a link to libm.so.6 on
# aarch64, where on x86_64 it is a linker script that names libm.so.6).
for name in 'libc\.so\.6' 'libm\.so(\.6)?' 'libc_nonshared\.a'; do
    opened=$(grep -oE "[^ ()]*/${name}\$" "${work}/probe.trace" | sort -u | tr '\n' ' ' || true)
    [[ -n ${opened} ]] || { cat "${work}/probe.trace"; die "the linker never opened ${name}"; }
    for f in ${opened}; do
        [[ $(readlink -f "${f}") == "${tooldir}"/* ]] || { cat "${work}/probe.trace"; die "${name} was taken from ${f}, not ${tooldir}"; }
    done
done

# Result: an ARM program for the standard runtime linker, nothing above
# GLIBC_2.35, none of the toolchain's newer names left dynamic, and no shared
# library besides glibc's own.
for program in probe dyn; do
    info=$(LC_ALL=C "${triple}-readelf" --file-header --program-headers --dynamic --version-info "${work}/${program}")
    grep -q 'Machine:.*AArch64' <<<"${info}" || die "${program} is not an AArch64 program"
    grep -Fq 'Requesting program interpreter: /lib/ld-linux-aarch64.so.1]' <<<"${info}" \
        || die "${program} does not ask for /lib/ld-linux-aarch64.so.1"
    versions=$(grep -oE 'GLIBC_[0-9.]+' <<<"${info}" | sort -uV | tr '\n' ' ')
    if grep -qE 'GLIBC_2\.(3[6-9]|[4-9][0-9])|GLIBC_[3-9]' <<<"${versions}"; then
        die "${program} imports glibc above 2.35: ${versions}"
    fi
    if "${triple}-nm" -D --undefined-only "${work}/${program}" | grep -qE '__isoc23_|arc4random'; then
        die "${program} still names a post-2.35 symbol dynamically"
    fi
    needed=$(awk '/\(NEEDED\)/ { sub(/^.*\[/, ""); sub(/\].*$/, ""); print }' <<<"${info}" | tr '\n' ' ')
    for library in ${needed}; do
        case "${library}" in
            libc.so.6|libm.so.6|ld-linux-aarch64.so.1) ;;
            *) die "${program} needs ${library}, which is not part of glibc" ;;
        esac
    done
    echo "glibc235 aarch64: ${program} imports ${versions}and needs ${needed}"
done
echo "glibc235 aarch64: ready, ${tooldir} holds glibc 2.35"
