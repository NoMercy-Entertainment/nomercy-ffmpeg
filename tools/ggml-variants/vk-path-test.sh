#!/bin/bash
# The Vulkan path switch of the nm_ggml layer (#148): build vk-path-test.c
# against the layer's own code and run every case, each in its own process.
#
# Unlike its neighbours this script builds no ggml and needs no Docker: it is
# handed a ggml that is built already, so it runs in seconds wherever that
# ggml runs (a container, WSL, a Linux box).
#
#   bash tools/ggml-variants/vk-path-test.sh <whisper.cpp> <prefix> [<vulkan prefix>]
#
#   <whisper.cpp>     the whisper.cpp v1.9.6 source the two prefixes were built
#                     from. Only ggml/src/ggml-backend-impl.h is read, for the
#                     fake GPU.
#   <prefix>          an installed build WITHOUT ggml's Vulkan backend
#                     (-DGGML_VULKAN=OFF -DBUILD_SHARED_LIBS=OFF), as
#                     tools/lyricsalign-lab/Dockerfile makes one.
#   <vulkan prefix>   optional: an installed build WITH it (-DGGML_VULKAN=ON),
#                     as vulkan-shim-test.sh makes one in ${WORK}/inst.
#
# Three programs come out of it, all from the same vk-path-test.c:
#
#   novulkan   the layer with -DNM_NO_VULKAN=1, the shape of the macOS builds
#              and the Linux CPU build: both functions answer -1 and write
#              nothing.
#   fake       the layer as on a Vulkan platform, on the ggml without Vulkan,
#              with the fake GPU of fake-gpu.c: a device that can be started
#              and says which variables it read at that moment. Run with the
#              guard's probe child (the device starts at the first
#              nm_ggml_backend_init(), the Linux order) and with
#              NOMERCY_VK_ICD_GUARD=0 (it starts inside the first
#              nm_ggml_gpu_usable(), the Windows order).
#   vulkan     the layer on the real ggml-vulkan, through the real loader.
#              What it shows depends on the machine: with a GPU, device 0 is
#              started and a matrix product is compared with the CPU's; with
#              only Mesa's lavapipe, the listing line ggml prints and a device
#              started straight from ggml's registry.
#
# The programs are linked dynamically, not -static as the releases are: Mesa's
# drivers crash a static binary while they are listed (the layer's guard then
# pins them away), and this test is about the variables, not about that.
set -u
REPO="${REPO:-$(cd "$(dirname "$0")/../.." && pwd)}"
WORK="${WORK:-/tmp/nm-vkpath}"
CC="${CC:-gcc}"
VKINC="${VKINC:-/usr/include}"

SRC="${1:-}"; CPU="${2:-}"; VK="${3:-}"
if [[ -z ${SRC} || -z ${CPU} || ! -f ${SRC}/ggml/src/ggml-backend-impl.h || ! -f ${CPU}/lib/libggml.a ]]; then
    echo "usage: $0 <whisper.cpp source> <prefix without vulkan> [<prefix with vulkan>]" >&2
    exit 2
fi

INC="${REPO}/scripts/includes"
HERE="${REPO}/tools/ggml-variants"
mkdir -p "${WORK}"

# A ggml built with OpenMP needs it on the link line too.
libs() {   # libs <prefix> [<extra archive>]
    local p="$1" omp=""
    nm "${p}/lib/libggml-cpu.a" 2>/dev/null | grep -q GOMP_ && omp="-fopenmp"
    echo "${p}/lib/libggml.a ${2:-} ${p}/lib/libggml-cpu.a ${p}/lib/libggml-base.a -lstdc++ -lm -lpthread -ldl ${omp}"
}

build() {   # build <name> <prefix> <flags...>
    local name="$1" prefix="$2"; shift 2
    # The layer in its fixed-level shape: the prefix is a stock ggml, whose
    # libggml-cpu.a already has the functions the variant half would define.
    # The backend-selection half, which is all of this test, is outside that
    # split and is the code the filters link.
    if ! ${CC} -O2 -Wall -I"${prefix}/include" -I"${SRC}/ggml/src" -I"${VKINC}" -I"${INC}" \
            -DNM_GGML_CPU_FIXED='"harness"' "$@" -o "${WORK}/vk-path-${name}"; then
        echo "FAIL: vk-path-${name} does not build"
        exit 1
    fi
    echo "built ${WORK}/vk-path-${name}"
}

build novulkan "${CPU}" -DNM_NO_VULKAN=1 \
    "${HERE}/vk-path-test.c" "${INC}/ggml_cpu_dispatch.c" $(libs "${CPU}")
build fake "${CPU}" -DNM_TEST_FAKE_GPU \
    "${HERE}/vk-path-test.c" "${HERE}/fake-gpu.c" "${INC}/ggml_cpu_dispatch.c" "${INC}/vk_loader_shim.c" $(libs "${CPU}")
if [[ -n ${VK} ]]; then
    [[ -f ${VK}/lib/libggml-vulkan.a ]] || { echo "FAIL: ${VK}/lib/libggml-vulkan.a is not there" >&2; exit 2; }
    build vulkan "${VK}" \
        "${HERE}/vk-path-test.c" "${INC}/ggml_cpu_dispatch.c" "${INC}/vk_loader_shim.c" $(libs "${VK}" "${VK}/lib/libggml-vulkan.a")
fi

ran=0
bad=0
out="${WORK}/last.txt"

# run <label> <program> [VAR=value ...] -- <case> [<flags>]
# The three variables are cleared first, so that a case sees only what it sets.
run() {
    local label="$1" prog="$2"; shift 2
    local envs=()
    while [[ $# -gt 0 && $1 != -- ]]; do envs+=("$1"); shift; done
    shift
    echo
    echo "== ${label}"
    env -u GGML_VK_DISABLE_COOPMAT -u GGML_VK_DISABLE_COOPMAT2 -u GGML_VK_DISABLE_F16 \
        ${envs[@]+"${envs[@]}"} "${WORK}/vk-path-${prog}" "$@" >"${out}" 2>&1
    local rc=$?
    cat "${out}"
    ran=$((ran + 1))
    if [[ ${rc} -ne 0 ]] || ! grep -q '^PASS$' "${out}"; then
        echo "   ^ exit ${rc}: NOT PASSED"
        bad=$((bad + 1))
    fi
}

# says <text>: the last run's output has this line, or the run counts as bad.
says() {
    if ! grep -qF -- "$1" "${out}"; then
        echo "   ^ expected a line with: $1"
        bad=$((bad + 1))
    fi
}

echo
echo "=================================================================="
echo "== the layer without Vulkan (-DNM_NO_VULKAN=1): -1, nothing written"
echo "=================================================================="
run "no request" novulkan -- none
says "path=-1"
run "a request before the first device start" novulkan -- early coopmat+f16
says "request(coopmat+f16)=-1"
says "after_request: GGML_VK_DISABLE_COOPMAT=(unset) GGML_VK_DISABLE_COOPMAT2=(unset) GGML_VK_DISABLE_F16=(unset)"
run "a request after it" novulkan -- late coopmat
says "request(coopmat)=-1"
run "two requests" novulkan -- twice
run "eight threads" novulkan -- threads

for guard in on off; do
    G=()
    order="the device starts at nm_ggml_backend_init(), the Linux order"
    if [[ ${guard} == off ]]; then
        G=(NOMERCY_VK_ICD_GUARD=0)
        order="the device starts inside nm_ggml_gpu_usable(), the Windows order"
    fi
    echo
    echo "=================================================================="
    echo "== the layer with the fake GPU; ${order}"
    echo "=================================================================="
    run "no request: the environment is left alone" fake NM_FAKE_GPU=ok ${G[@]+"${G[@]}"} -- none
    says "path=0 (none)"
    says "fake_gpu_read_at_start=0 expected=0"

    run "request coopmat before the first start: granted, both variables set" fake NM_FAKE_GPU=ok ${G[@]+"${G[@]}"} -- early coopmat
    says "request(coopmat)=1"
    says "after_request: GGML_VK_DISABLE_COOPMAT=1 GGML_VK_DISABLE_COOPMAT2=1 GGML_VK_DISABLE_F16=(unset)"
    says "path=1 (coopmat)"
    says "fake_gpu_read_at_start=3 expected=3"

    run "request f16 before the first start: granted, its variable alone" fake NM_FAKE_GPU=ok ${G[@]+"${G[@]}"} -- early f16
    says "after_request: GGML_VK_DISABLE_COOPMAT=(unset) GGML_VK_DISABLE_COOPMAT2=(unset) GGML_VK_DISABLE_F16=1"
    says "path=2 (f16)"
    says "fake_gpu_read_at_start=4 expected=4"

    run "request both before the first start" fake NM_FAKE_GPU=ok ${G[@]+"${G[@]}"} -- early coopmat+f16
    says "path=3 (coopmat+f16)"
    says "fake_gpu_read_at_start=7 expected=7"

    run "a variable the user set keeps its value" fake NM_FAKE_GPU=ok GGML_VK_DISABLE_COOPMAT=keepme ${G[@]+"${G[@]}"} -- early coopmat
    says "after_request: GGML_VK_DISABLE_COOPMAT=keepme GGML_VK_DISABLE_COOPMAT2=1 GGML_VK_DISABLE_F16=(unset)"
    says "path=1 (coopmat)"

    run "one of the two coopmat variables alone is not the exact path" fake NM_FAKE_GPU=ok GGML_VK_DISABLE_COOPMAT=1 ${G[@]+"${G[@]}"} -- none
    says "path=0 (none)"
    says "fake_gpu_read_at_start=1 expected=1"

    run "the user's own variables are reported without a request" fake NM_FAKE_GPU=ok \
        GGML_VK_DISABLE_COOPMAT=1 GGML_VK_DISABLE_COOPMAT2=1 GGML_VK_DISABLE_F16=1 ${G[@]+"${G[@]}"} -- none
    says "path=3 (coopmat+f16)"

    run "request coopmat after the first start: too late, nothing written" fake NM_FAKE_GPU=ok ${G[@]+"${G[@]}"} -- late coopmat
    says "request(coopmat)=0"
    says "after_request: GGML_VK_DISABLE_COOPMAT=(unset) GGML_VK_DISABLE_COOPMAT2=(unset) GGML_VK_DISABLE_F16=(unset)"
    says "path=0 (none)"
    says "fake_gpu_read_at_start=0 expected=0"
    if [[ ${guard} == off ]]; then
        # The device was started by the discovery, before the request came.
        says "fake_gpu_starts_before_request=1"
    fi

    run "request both after the first start" fake NM_FAKE_GPU=ok ${G[@]+"${G[@]}"} -- late coopmat+f16
    says "request(coopmat+f16)=0"

    run "a late request for what the user set anyway is answered yes" fake NM_FAKE_GPU=ok \
        GGML_VK_DISABLE_COOPMAT=1 GGML_VK_DISABLE_COOPMAT2=1 ${G[@]+"${G[@]}"} -- late coopmat
    says "request(coopmat)=1"
    says "path=1 (coopmat)"

    run "two requests add up" fake NM_FAKE_GPU=ok ${G[@]+"${G[@]}"} -- twice
    says "request(coopmat)=1 request(f16)=1 path=3 (coopmat+f16) late_request(coopmat+f16)=1"

    run "a GPU that is listed and does not start: the layer hands back the CPU" fake NM_FAKE_GPU=init-fails ${G[@]+"${G[@]}"} -- early coopmat
    says "started=cpu"
    says "path=1 (coopmat)"

    # The limit the header names: the layer answers what it kept, and a device
    # that starts after somebody else changed the variables reads those.
    run "variables set behind the layer after the choice: the answer stays, the device reads them" fake NM_FAKE_GPU=ok ${G[@]+"${G[@]}"} -- behind coopmat
    says "path_after=0 (none)"
    says "fake_gpu_read_at_start=3 expected=3"
done

echo
echo "=================================================================="
echo "== eight threads ask while the choice becomes final, 20 times"
echo "=================================================================="
for i in $(seq 1 20); do
    env -u GGML_VK_DISABLE_COOPMAT -u GGML_VK_DISABLE_COOPMAT2 -u GGML_VK_DISABLE_F16 \
        NM_FAKE_GPU=ok "${WORK}/vk-path-fake" threads >"${out}" 2>&1
    rc=$?
    ran=$((ran + 1))
    if [[ ${rc} -ne 0 ]] || ! grep -q '^PASS$' "${out}"; then
        cat "${out}"
        echo "   ^ exit ${rc}: NOT PASSED"
        bad=$((bad + 1))
    fi
    grep '^granted=' "${out}"
done

if [[ -n ${VK} ]]; then
    echo
    echo "=================================================================="
    echo "== the layer on the real ggml-vulkan, this machine's own devices"
    echo "=================================================================="
    run "no request" vulkan NM_VK_PATH_COMPUTE=1 -- none
    run "request both before the first start" vulkan NM_VK_PATH_COMPUTE=1 -- early coopmat+f16
    says "request(coopmat+f16)=1"
    says "path=3 (coopmat+f16)"
    # ggml's own listing line, when this machine lists a device at all: it has
    # to show what the request set.
    if grep -q 'ggml_vulkan: 0 = ' "${out}"; then
        says "| fp16: 0 |"
        says "matrix cores: none"
    fi
    run "request both after the first start" vulkan NM_VK_PATH_COMPUTE=1 -- late coopmat+f16
    says "request(coopmat+f16)=0"
    says "path=0 (none)"
    run "two requests add up" vulkan -- twice
    run "eight threads" vulkan -- threads

    # A machine without a GPU still has a Vulkan device where Mesa is
    # installed: lavapipe. ggml lists it only when told to
    # (GGML_VK_VISIBLE_DEVICES), and the layer refuses it as a software
    # rasteriser, so it is started straight from ggml's registry, as
    # whisper.cpp starts its device.
    LVP=/usr/share/vulkan/icd.d/lvp_icd.json
    [[ -f ${LVP} ]] || LVP=$(ls /usr/share/vulkan/icd.d/lvp_icd*.json 2>/dev/null | head -1)
    if [[ -n ${LVP} && -f ${LVP} ]]; then
        echo
        echo "=================================================================="
        echo "== the layer on the real ggml-vulkan, Mesa's lavapipe (${LVP})"
        echo "=================================================================="
        L=(VK_ICD_FILENAMES="${LVP}" VK_DRIVER_FILES="${LVP}" GGML_VK_VISIBLE_DEVICES=0 NM_VK_PATH_RAW_DEVICE=1)
        run "no request" vulkan "${L[@]}" -- none
        says "ggml_vulkan: 0 = "
        run "request f16 before the first start: ggml's listing shows it" vulkan "${L[@]}" -- early f16
        says "| fp16: 0 |"
        says "path=2 (f16)"
        run "request both before the first start" vulkan "${L[@]}" -- early coopmat+f16
        says "| fp16: 0 |"
        says "matrix cores: none"
        run "request f16 after the first start: too late" vulkan "${L[@]}" -- late f16
        says "request(f16)=0"
        says "path=0 (none)"
        # ggml's listing line is printed when the registry is built and is not
        # the device's choice: here it says fp16: 1, and the device that starts
        # after the variable was set behind the layer computes without it
        # (compare its raw_vs_cpu_max_relative with the two runs above).
        run "f16 set behind the layer after the listing: the listing line is not the device's choice" vulkan "${L[@]}" -- behind f16
        says "| fp16: 1 |"
        says "path_after=0 (none)"
    else
        echo
        echo "(no lavapipe manifest under /usr/share/vulkan/icd.d: those cases were not run)"
    fi
fi

echo
echo "${ran} runs, ${bad} not passed"
[[ ${bad} -eq 0 ]] || exit 1
exit 0
