#!/bin/bash
# Linux x86_64 and aarch64: static codecs/C++/OpenMP, dynamic glibc base.
set -euo pipefail
# FFmpeg make decorates exported CC with its quiet command printer.
compiler=${LINUX_LINK_CC:-${CC:-}}
: "${compiler:?Linux target C compiler must be set}"
if [[ $# == 1 && ( $1 == --version || $1 == -v ) ]]; then
    exec "${compiler}" "$@"
fi

args=()
openmp=0
for arg in "$@"; do
    case "${arg}" in
        -static|-static-pie)
            echo 'Linux hardware build requires the dynamic base runtime; fully static linking is not supported' >&2
            exit 1 ;;
        # Do not let the compiler driver append a shared libgomp dependency.
        -fopenmp) openmp=1 ;;
        -lc|-lm|-lmvec|-lpthread|-ldl|-lrt|-lutil)
            args+=("-Wl,--push-state,-Bdynamic" "${arg}" "-Wl,--pop-state") ;;
        -l*) args+=("-Wl,--push-state,-Bstatic" "${arg}" "-Wl,--pop-state") ;;
        *) args+=("${arg}") ;;
    esac
done
runtime=(-lstdc++)
if [[ ${openmp} == 1 ]]; then runtime+=(-lgomp); fi
# libgcc a second time, after libgcc_eh: on aarch64 the unwinder in
# libgcc_eh.a calls the out-of-line atomics (__aarch64_cas8_acq_rel) that
# live in libgcc.a, and a static archive is read once, in order. On x86_64
# nothing is left to resolve by then and the repeat takes no member.
runtime+=(-lgcc -lgcc_eh -lgcc)

# Retain target crt startup objects, but replace compiler-added runtime DSOs.
exec "${compiler}" -no-pie -nodefaultlibs "${args[@]}" \
    -Wl,--push-state,-Bstatic "${runtime[@]}" -Wl,--pop-state \
    -Wl,--push-state,-Bdynamic -lpthread -ldl -lrt -lm -lc -Wl,--pop-state
