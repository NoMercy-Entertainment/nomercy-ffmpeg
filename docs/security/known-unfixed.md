# Known vulnerabilities without an upstream fix

The CVEs below cover a version this repository builds, and no release of
the project that owns the code fixes them yet. Everything that has a fixed
release is on it (see UPDATE.md), and where the fix exists only in the
project's source and applies to the version built here, the build applies
it: FFmpeg, OpenSSL, openjpeg, leptonica, expat, glib, libcdio and libaacs. Checked on
2026-11-12 against the CVE records (cve.org), OSV, the Debian security
tracker and NVD; rechecked before every release, last on 2026-11-28 (NVD
records published or modified since 2026-11-21, every bundled version
against the Debian tracker's fixed versions, and the Rust lock files against
OSV), on 2026-12-02 for the days since, on 2026-12-04 (NVD records
published or modified since 2026-12-01, and the npm lock file against OSV)
and on 2026-12-07 (NVD records published or modified since 2026-12-03, the
Debian tracker, the Rust and npm lock files against OSV, and every pinned
version against its project's newest release), and on 2026-12-08 for the
hours since (NVD, OSV, new upstream releases). The FFmpeg section was redone on
2026-11-21 for FFmpeg 9.1 and extended on 2026-11-28. On 2026-11-28 about
fifty bundled libraries moved to a newer version; every row below was
checked again against the version it names now, in the project's source
where the record does not say.

"Not in this build" means the code is not compiled into the binaries: the
library or the FFmpeg component is not enabled on any platform.

## FFmpeg 9.1 (2 CVEs)

FFmpeg 9.1 (2026-11-20) fixes 121 of the 125 CVEs that were listed here
against 9.0.2, and CVE-2026-133519 (dvdvideo demuxer, published 2026-11-20).
Checked on 2026-11-21, per fix commit and not per version range: the commit
is an ancestor of the tag `n9.1`, or its cherry-pick on `release/9.1` before
the tag has the same patch-id. The release tarball this build uses is
byte-identical to that tag.

Three of the other four have a fix on FFmpeg's master that 9.1 does not
carry. This build applies those fixes (scripts/69-ffmpeg-security-backports.sh):

| CVE | fix | where |
|---|---|---|
| CVE-2026-125243 | 60bc31fcf654 | uninitialized memory disclosure in ff_jpegls_decode_picture() in libavcodec/jpeglsdec.c |
| CVE-2026-125208, CVE-2026-125270 | b8f159858e2f | out-of-bounds write and read in v4l2_buffer_swframe_to_buf() in libavcodec/v4l2_buffers.c |

Two have no fix in any release:

| CVE | published | where |
|---|---|---|
| CVE-2026-120210 | 2026-10-31 | path traversal vulnerability in the IMF demuxer; the fix is an open pull request (FFmpeg PR 25341), not merged on master |
| CVE-2026-137076 | 2026-11-25 | "through 9.1": avcodec_flush_buffers() keeps the decoder's frame buffer pool, so a program that reuses one decoder context for several users can show one user picture data of another. The ffmpeg program opens a decoder per input |

The CVE records still say "through 9.0.2" for the 125 (newest record update
2026-11-14), so a scanner that reads the version range reports none of them
on 9.1, CVE-2026-120210 included.

From 2026-11-24 to 2026-11-27, 51 more FFmpeg records were published. 46
say "before 9.1" and 3 "before 8.1.3"; for those the fix commits were
compared with the 9.1 release tarball, and the lines each fix adds are in
it, or the code was fixed in another form. The other two say "through 9.1":
CVE-2026-137076 above, and CVE-2026-135733 (the zmq and azmq filters listen
on every interface), which is not in this build: no platform enables libzmq.

## Other libraries

| library (version built) | CVEs | note |
|---|---|---|
| OpenSSL 4.0.4 | CVE-2026-121481, CVE-2026-95690 | records of 2026-11-18 that no OpenSSL advisory names: EVP_EncodeBlock() with a length near INT_MAX, which the caller has to pass itself, and memory use of the DTLS handshake reassembly. 4.0.4 (2026-12-01), the newest 4.0 release, names neither in its changes, and on 2026-12-02 no commit on the 4.0 branch changes the code they are in |
| openjpeg 2.5.4 | CVE-2026-107080, CVE-2023-39327, CVE-2023-39329, CVE-2023-39328 | 2.5.4 is the newest release. The first is on the encoder side. The other three are denial of service on a crafted image: upstream issues 1472 and 1474 are open, 1476 was closed as not planned. CVE-2026-6192 is fixed here with the commit of upstream's master, and so is an out-of-bounds write in the decoder that has no CVE id (opj_j2k_read_sod, upstream issue 1620, commit 91d08b11) (scripts/35-openjpeg.sh) |
| libbluray 1.5.2 | CVE-2026-112282, CVE-2026-112283 | the records say "through 1.5.1"; 1.5.2 (2026-12-01), the newest release, does not change the file both are in (clpi_parse.c) |
| libdvdnav 7.0.0 | CVE-2026-112058 | "through 7.0.0", the newest release |
| gdk-pixbuf 2.44.8 | CVE-2026-81893, CVE-2026-16768, CVE-2026-18090 | the fix commit of the first is in no release; FFmpeg's librsvg decoder does not call the pixbuf loaders |
| expat 2.11.0 | CVE-2025-66382 | 2.11.0 (2026-11-23) is the newest release. Processing time on a crafted document; the upstream issue (1076) is open. Windows x64 only, probably not linked. CVE-2026-137992, CVE-2026-141595 and CVE-2026-141596 are fixed here with the commits of upstream's master (scripts/50-librsvg.sh); the last two were merged there on 2026-12-02 |
| libxml2 2.15.4 | CVE-2026-137067, CVE-2026-137068, CVE-2026-137069, CVE-2026-137072, CVE-2026-137073, CVE-2026-137074, CVE-2026-137075, CVE-2026-137082 | published 2026-11-25, "through 2.15.4", the newest release; on 2026-11-28 the 2.15 branch equals that tag. All eight need a program that reuses an xmlTextReader, a parser context after SAX1 parsing, or an xmlBuffer. No source in the base image calls those interfaces; FFmpeg parses with xmlReadMemory() |
| libvorbis 1.3.7 | CVE-2026-137078, CVE-2026-137079 | published 2026-11-25, "through 1.3.7", the newest release. Both are in libvorbisfile, which FFmpeg does not use and which is not linked |
| giflib 6.1.3 | CVE-2026-26740 | fixed only in the repository head; giflib is not linked into the ffmpeg binary |
| libass 0.17.5 | CVE-2026-95127 | reported against 0.17.5, the newest release |
| cairo 1.18.6 | CVE-2025-50422 | the record says "through 1.18.4" and predates 1.18.6, the newest release; 1.18.6 still has the assertion the record is about (src/cairo-ft-font.c), and the merge request with the fix is open |
| whisper.cpp 1.9.6 | CVE-2026-17513, CVE-2026-10298 | both stop the program (an assertion) on a crafted model file; a model file is something the user chooses. The upstream issues (3924, 3807) were closed as not planned. 1.9.6 is the newest release. CVE-2026-17512, which was listed here as undecidable, is fixed in 1.9.6 |
| libtiff 4.7.2 | CVE-2026-52492 | in the rgb2ycbcr tool, which is not shipped |
| libstdc++ (GCC 13.3.0, Ubuntu 24.04's `gcc-13`) | CVE-2026-125709, CVE-2026-102010, CVE-2026-114690, CVE-2026-114691, CVE-2026-115455, CVE-2026-115456, CVE-2026-95619 | linked statically where the toolchain is GCC. The first: a failed byte-wise `putc()` on a file stream, fixed in no GCC release. The other five (the pb_ds priority queue, parallel-mode search, `vector<bool>` with a huge count, `bitset` from a wide stream, `std::from_chars`): Ubuntu 24.04 has no fixed `gcc-13` package, and that is the compiler of the base image. Of the interfaces they are in, the sources in the base image use only `std::from_chars`, in one file of libplacebo. The seventh (2026-09-22, an integer overflow in the aligned `operator new`) was missing from this row until 2026-12-07: GCC's fix says Linux is not affected and that on Windows the C runtime checks the size itself, except under Wine, so it reaches the Windows x64 build only when that runs under Wine |

## Not counted here

- expat CVE-2026-139881 (2026-11-30, "2.2.3 through 2.11.0") is in a call
  that is not compiled on Windows, the one platform that builds expat.
- expat CVE-2026-137951 (2026-11-27, "2.6.0 through 2.11.0") needs a build
  with XML_GE=0 and XML_UNICODE. This build sets neither.
- whisper.cpp CVE-2025-14569 is in an example program (common-whisper.cpp),
  not in the library.
- Ten CUDA Toolkit records "before 13.0.0" (CVE-2025-23248, -23255, -23271,
  -23308, -23338, -23339, -23340, -23346 in the nvdisasm and cuobjdump
  tools, CVE-2025-23273 and -23275 in nvJPEG). The build image is CUDA
  12.9.2, because 13 drops the GPUs and drivers this build supports; neither
  the tools nor nvJPEG are in the binaries.
- glib CVE-2026-86469 was listed above until 2026-12-07. The fix reached
  glib's main branch on 2026-11-30 (commit 375b6994) and is applied here
  (the two librsvg scripts), as CVE-2026-140063 (GDBus) is.
- npm packages in the lock file of the client (`clients/npm`), all of them
  development tools that are not in the published package: picomatch 4.0.7
  has CVE-2026-138148 (a `**` pattern does not match a name with a line
  break in it) and no newer release; the fix is on its master. Everything
  else in the lock file is past every record found on 2026-12-07.
- Rust crates in the librsvg 2.63.4 and rav1e 0.8.1 lock files, checked
  against OSV on 2026-11-28 and 2026-12-07: two advisories are newer than
  2026-11-20, RUSTSEC-2026-0649 and RUSTSEC-2026-0650 in serde_json (2026-12-06), which both lock
  files have only for tests and benchmarks (and rav1e's optional `tracing`
  feature, which is off). The three
  with a fixed release that reach a static library are moved to it:
  crossbeam-epoch 0.9.21 and anyhow 1.0.105 in scripts/21-librav1e.sh, url
  2.5.9 (RUSTSEC-2026-0592) in the two librsvg scripts. Not in any shipped
  library: rustix in librsvg (through tempfile, a test dependency),
  tracing-subscriber, rustix, git2, libz-sys and url 2.5.4 (it comes in
  through git2) in rav1e (the command-line tool or the build script). Left: crates marked unmaintained (chrono,
  paste, core2) and rand's "unsound with a custom logger" note in rav1e,
  none of which is a vulnerability.
