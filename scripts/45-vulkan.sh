#!/bin/bash

if [[ ${TARGET_OS} == darwin ||
      ( ${TARGET_OS} == linux && ${ARCH} == x86_64 && ${LINUX_BUILD_VARIANT:-hardware} == cpu ) ]]; then
    exit 255
fi

cd /build/vulkan-headers
find . -type f -name '*' -exec sed -i 's/-lshaderc_shared/-lshaderc_combined/' {} +
mkdir build && cd build
cmake -GNinja -S .. -B . \
    ${CMAKE_COMMON_ARG} \
    -DBUILD_TESTING=OFF 2>&1 | log

if [ ${PIPESTATUS[0]} -ne 0 ]; then
    exit 1
fi

ninja -j$(nproc) && ninja install
if [ $? -ne 0 ]; then
    echo "vulkan-headers failed to build or install"
    exit 1
fi
rm -rf /build/vulkan-headers
echo "prefix=${PREFIX}" >${PREFIX}/lib/pkgconfig/vulkan.pc
echo "exec_prefix=\${prefix}" >>${PREFIX}/lib/pkgconfig/vulkan.pc
echo "libdir=\${prefix}/lib" >>${PREFIX}/lib/pkgconfig/vulkan.pc
echo "includedir=\${prefix}/include" >>${PREFIX}/lib/pkgconfig/vulkan.pc
echo "" >>${PREFIX}/lib/pkgconfig/vulkan.pc
echo "Name: Vulkan" >>${PREFIX}/lib/pkgconfig/vulkan.pc
echo "Description: Vulkan Headers" >>${PREFIX}/lib/pkgconfig/vulkan.pc
# The version the installed headers declare, not a number typed here: this
# line said 1.4.307 while the headers were 1.4.353. All three parts are read
# from vulkan_core.h: major and minor from VK_HEADER_VERSION_COMPLETE, the
# patch number from VK_HEADER_VERSION.
vk_core_h=${PREFIX}/include/vulkan/vulkan_core.h
vk_header_patch=$(sed -n 's/^#define VK_HEADER_VERSION \([0-9][0-9]*\)$/\1/p' ${vk_core_h})
vk_header_majmin=$(sed -n 's/^#define VK_HEADER_VERSION_COMPLETE VK_MAKE_API_VERSION(0, \([0-9][0-9]*\), \([0-9][0-9]*\), VK_HEADER_VERSION)$/\1.\2/p' ${vk_core_h})
if [ -z "${vk_header_patch}" ] || [ -z "${vk_header_majmin}" ]; then
    log "Error: cannot read the Vulkan header version from ${vk_core_h} (major.minor '${vk_header_majmin}', patch '${vk_header_patch}')"
    exit 1
fi
echo "Version: ${vk_header_majmin}.${vk_header_patch}" >>${PREFIX}/lib/pkgconfig/vulkan.pc
echo "" >>${PREFIX}/lib/pkgconfig/vulkan.pc
echo "Libs: -L\${libdir} -lvulkan" >>${PREFIX}/lib/pkgconfig/vulkan.pc
echo "Cflags: -I\${includedir}" >>${PREFIX}/lib/pkgconfig/vulkan.pc

# shaderc
cd /build/shaderc
# The source from the mirror holds what ./utils/git-sync-deps fetches (seven
# more repositories, at the commits shaderc's DEPS file names), so no platform
# build clones them again.
for shaderc_dep in abseil_cpp effcee glslang googletest re2 spirv-headers spirv-tools; do
    if [ ! -d "third_party/${shaderc_dep}/.git" ]; then
        log "Error: shaderc's third_party/${shaderc_dep} is missing from the source"
        exit 1
    fi
done
find . -type f -name '*' -exec sed -i 's/-lshaderc_shared/-lshaderc_combined/' {} +
mkdir -p build && cd build
cmake -GNinja -S .. -B . \
    ${CMAKE_COMMON_ARG} \
    -DSHADERC_SKIP_TESTS=ON -DSHADERC_SKIP_EXAMPLES=ON -DSHADERC_SKIP_COPYRIGHT_CHECK=ON \
    -DENABLE_EXCEPTIONS=ON -DENABLE_CTEST=OFF -DENABLE_GLSLANG_BINARIES=OFF -DSPIRV_SKIP_EXECUTABLES=ON \
    -DSPIRV_TOOLS_BUILD_STATIC=ON -DBUILD_SHARED_LIBS=OFF \
    -DSHADERC_SKIP_TESTS=ON -DSHADERC_ENABLE_SHARED_CRT=ON 2>&1 | log

if [ ${PIPESTATUS[0]} -ne 0 ]; then
    exit 1
fi

ninja -j$(nproc) && ninja install
if [ $? -ne 0 ]; then
    echo "shaderc failed to build or install"
    exit 1
fi
if [ ! -f "${PREFIX}/lib/pkgconfig/shaderc.pc" ]; then
    echo "shaderc.pc is missing after install"
    exit 1
fi
cp libshaderc_util/libshaderc_util.a ${PREFIX}/lib
echo "Libs.private: -lstdc++" >>${PREFIX}/lib/pkgconfig/shaderc.pc
echo "Libs.private: -lstdc++" >>${PREFIX}/lib/pkgconfig/shaderc_static.pc
echo "Libs.private: -lstdc++" >>${PREFIX}/lib/pkgconfig/shaderc_combined.pc
rm -rf /build/shaderc
# spirv-cross
cd /build/spirv-cross
export VER_MAJ="$(grep 'set(spirv-cross-abi-major' CMakeLists.txt | sed -re 's/.* ([0-9]+)\)/\1/')"
export VER_MIN="$(grep 'set(spirv-cross-abi-minor' CMakeLists.txt | sed -re 's/.* ([0-9]+)\)/\1/')"
export VER_PCH="$(grep 'set(spirv-cross-abi-patch' CMakeLists.txt | sed -re 's/.* ([0-9]+)\)/\1/')"
export VER_FULL="$VER_MAJ.$VER_MIN.$VER_PCH"
find . -type f -name '*' -exec sed -i 's/-lshaderc_shared/-lshaderc_combined/' {} +
mkdir -p build && cd build
cmake -S .. -B . \
    ${CMAKE_COMMON_ARG} \
    -DSPIRV_CROSS_SHARED=OFF -DSPIRV_CROSS_STATIC=ON -DSPIRV_CROSS_CLI=OFF -DSPIRV_CROSS_ENABLE_TESTS=OFF -DSPIRV_CROSS_FORCE_PIC=ON -DSPIRV_CROSS_ENABLE_CPP=OFF 2>&1 | log

if [ ${PIPESTATUS[0]} -ne 0 ]; then
    exit 1
fi

make -j$(nproc) && make install
if [ $? -ne 0 ]; then
    echo "spirv-cross failed to build or install"
    exit 1
fi
echo "prefix=${PREFIX}" >${PREFIX}/lib/pkgconfig/spirv-cross.pc
echo "exec_prefix=\${prefix}" >>${PREFIX}/lib/pkgconfig/spirv-cross.pc
echo "libdir=\${prefix}/lib" >>${PREFIX}/lib/pkgconfig/spirv-cross.pc
echo "sharedlibdir=\${prefix}/lib" >>${PREFIX}/lib/pkgconfig/spirv-cross.pc
echo "includedir=\${prefix}/include/spirv_cross" >>${PREFIX}/lib/pkgconfig/spirv-cross.pc
echo "" >>${PREFIX}/lib/pkgconfig/spirv-cross.pc
echo "Name: spirv-cross-c-shared" >>${PREFIX}/lib/pkgconfig/spirv-cross.pc
echo "Description: C API for SPIRV-Cross" >>${PREFIX}/lib/pkgconfig/spirv-cross.pc
echo "Version: ${VER_FULL}" >>${PREFIX}/lib/pkgconfig/spirv-cross.pc
echo "" >>${PREFIX}/lib/pkgconfig/spirv-cross.pc
echo "Requires:" >>${PREFIX}/lib/pkgconfig/spirv-cross.pc
echo "Libs: -L\${libdir} -L\${sharedlibdir} -lspirv-cross-c -lspirv-cross-glsl -lspirv-cross-hlsl -lspirv-cross-reflect -lspirv-cross-msl -lspirv-cross-util -lspirv-cross-core -lstdc++" >>${PREFIX}/lib/pkgconfig/spirv-cross.pc
echo "Cflags: -I\${includedir}" >>${PREFIX}/lib/pkgconfig/spirv-cross.pc
cp ${PREFIX}/lib/pkgconfig/spirv-cross.pc ${PREFIX}/lib/pkgconfig/spirv-cross-c-shared.pc
rm -rf /build/spirv-cross

# libplacebo
cd /build/libplacebo
# The source from the mirror holds the submodules (git submodule update
# --init --recursive was run when it was made).
for placebo_dep in 3rdparty/glad 3rdparty/jinja 3rdparty/markupsafe 3rdparty/Vulkan-Headers 3rdparty/fast_float; do
    if [ -z "$(ls -A "${placebo_dep}" 2>/dev/null)" ]; then
        log "Error: libplacebo's ${placebo_dep} is missing from the source"
        exit 1
    fi
done
sed -i 's/DPL_EXPORT/DPL_STATIC/' src/meson.build
find . -type f -name '*' -exec sed -i 's/-lshaderc_shared/-lshaderc_combined/' {} +
mkdir -p build && cd build
meson --prefix=${PREFIX} \
    --buildtype=release \
    --default-library=static \
    -Dvulkan=enabled \
    -Dvk-proc-addr=disabled \
    -Dvulkan-registry=${PREFIX}/share/vulkan/registry/vk.xml \
    -Dshaderc=enabled \
    -Dglslang=disabled \
    -Ddemos=false \
    -Dtests=false \
    -Dbench=false \
    -Dfuzz=false \
    --cross-file="/build/cross_file.txt" .. 2>&1 | log

if [ ${PIPESTATUS[0]} -ne 0 ]; then
    exit 1
fi

ninja -j$(nproc) && ninja install
if [ $? -ne 0 ]; then
    echo "libplacebo failed to build or install"
    exit 1
fi
if [ ! -f "${PREFIX}/lib/pkgconfig/libplacebo.pc" ]; then
    echo "libplacebo.pc is missing after install"
    exit 1
fi
echo "Libs.private: -lstdc++" >>${PREFIX}/lib/pkgconfig/libplacebo.pc
sed -i 's/-lshaderc_shared/-lshaderc_combined/' ${PREFIX}/lib/pkgconfig/libplacebo.pc

# FFmpeg resolves libplacebo through pkg-config with --static, and reports
# nothing but "not found" when that fails - 80 minutes after this script
# said it succeeded. Ask the same question here, while the answer is cheap.
if ! pkg-config --static --cflags --libs libplacebo >/dev/null 2>&1; then
    echo "libplacebo is installed but pkg-config cannot resolve it:"
    pkg-config --print-errors --static --cflags --libs libplacebo 2>&1 || true
    exit 1
fi
libplacebo_installed_version=$(pkg-config --modversion libplacebo 2>/dev/null)
if [ -z "${libplacebo_installed_version}" ]; then
    echo "libplacebo.pc carries no version, so FFmpeg's version test cannot pass"
    exit 1
fi
echo "libplacebo ${libplacebo_installed_version} resolves through pkg-config"

rm -rf /build/libplacebo

# FFmpeg 9.0 dropped --enable-libshaderc (and --enable-libglslang): it no longer
# links a SPIR-V compiler library, it invokes a host glslc/glslangValidator
# binary at build time to compile the Vulkan shaders. Passing the old flag is a
# hard "Unknown option" configure failure. The host compiler comes from the
# glslang-tools package installed in ffmpeg-base.dockerfile; without it
# configure silently disables spirv_compiler and every *_vulkan filter with it.
# shaderc is still built above because libplacebo links it (-Dshaderc=enabled).
add_enable "--enable-vulkan --enable-libplacebo"

exit 0
