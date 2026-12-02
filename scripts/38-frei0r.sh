#!/bin/bash

# FFmpeg needs one header from frei0r: the plugin API. The plugins themselves
# are not built or shipped (FFmpeg loads whatever the user has installed), so
# nothing is compiled here. Up to 3.2.1 this script ran frei0r's CMake only to
# get frei0r.pc out of frei0r.pc.in. The CMake of 3.7 wants OpenGL and EGL on
# Linux for a plugin (shadert0y), and 3.x's CMake writes "3.0.0" as the
# version unless told otherwise, so the file is filled in here instead.
cd /build/frei0r

if [[ -z "${frei0r_version}" || ! -f frei0r.pc.in || ! -f include/frei0r.h ]]; then
    log "Error: frei0r: no version in the environment, or frei0r.pc.in / include/frei0r.h missing."
    exit 1
fi

mkdir -p ${PREFIX}/include ${PREFIX}/lib/pkgconfig
cp include/frei0r.h ${PREFIX}/include/frei0r.h
sed -e "s|@prefix@|${PREFIX}|g" \
    -e "s|@exec_prefix@|${PREFIX}|g" \
    -e "s|@libdir@|${PREFIX}/lib|g" \
    -e "s|@includedir@|${PREFIX}/include|g" \
    -e "s|@PROJECT_VERSION@|${frei0r_version}|g" \
    frei0r.pc.in >${PREFIX}/lib/pkgconfig/frei0r.pc

if grep -q '@' ${PREFIX}/lib/pkgconfig/frei0r.pc; then
    log "Error: frei0r.pc still has an unfilled @placeholder@."
    exit 1
fi

echo "Libs.private: -lstdc++" >>${PREFIX}/lib/pkgconfig/frei0r.pc

if [[ ! -f "${PREFIX}/include/frei0r.h" ]]; then
    log "Error: frei0r.h was not installed."
    exit 1
fi

if [[ ! -f "${PREFIX}/lib/pkgconfig/frei0r.pc" ]]; then
    log "Error: frei0r.pc was not installed."
    exit 1
fi

rm -rf /build/frei0r

add_enable "--enable-frei0r"

exit 0
