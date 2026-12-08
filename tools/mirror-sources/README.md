# The sources mirror

Every source the build downloads comes from one place:
<https://github.com/NoMercy-CI-Mirrors/sources>. Each source is one file in
one release there, and the build uses it only if its SHA-256 is the one
written in the build file.

## Why

The build used to clone about sixty repositories from GitHub for the base
image, and more in each of the seven platform builds. GitHub refuses a burst
of that size from one address. The refusal looks like a missing repository
(`could not read Username for 'https://github.com'`) and on 2026-12-04 it
outlasted five retries. A release file is one plain download.

It also fixes what a build is made of: a tag or a branch that moves upstream
no longer changes the build.

## The two kinds of file

| kind | in the mirror | in the build |
|---|---|---|
| a git source | `<name>-<version>.tar.gz`: the directory `git clone` gave, `.git` included, with the submodules the build needs | `fetch-source <release> <sha256> <directory>` |
| an upstream file (a release tarball, a header) | the file under its own name, unmodified | `fetch-pinned <file> <sha256> <mirror url> <upstream url>` |

`fetch-source` and `fetch-pinned` are two small scripts the base image
installs in `/usr/local/bin` (`ffmpeg-base.dockerfile`). The platform builds
have them too.

A git source has no second place to come from: nobody else serves that
file. An upstream file falls back to its origin when the mirror does not
answer, with the same SHA-256 check.

## A version bump

1. Make the file and upload it. On Linux (WSL counts):

   ```sh
   tools/mirror-sources/mirror-git-source.sh --upload libbluray-1.5.3 \
       'git clone --branch 1.5.3 https://github.com/NoMercy-CI-Mirrors/libbluray.git tree'
   ```

   Use the commands the build used for that source, with `tree` as the
   directory. The script prints the release name and the SHA-256.

   For an upstream file: download it, check it against what its project
   publishes, and `gh release create <name>-<version> <file> -R NoMercy-CI-Mirrors/sources`.

2. Put the new version and the new SHA-256 in the build file.
3. Add the row to the README of the mirror.

A build with a new version and no file in the mirror stops at that source
and names it.

## The four NoMercy sources

beatdetect, keydetect, stemsplit and OmniDrive are taken at their newest
release, so the build files hold no version and no SHA-256 for them. CI asks
Forgejo's API for the newest tag once per run. The source itself comes from
the mirror first and from Forgejo second:

| source | in the mirror | second place |
|---|---|---|
| a filter | release `ffmpeg-<filter>-<version>`, file `af_<filter>.c` | Forgejo's API, `raw/src/af_<filter>.c?ref=v<version>` |
| OmniDrive | release `omnidrive-<version>`, a git source as above | a clone from Forgejo |

Not Forgejo's web route (`/FiLL/<repo>/raw/tag/...`): on 2026-12-05 it began
to answer with a "Making sure you're not a bot!" page and HTTP 200, and a
build stopped on it after two and a half hours.

The upscale filter (`scripts/70-upscale.sh`) is a fifth source of this kind
and the exception to the mirror: it comes from Forgejo's API only, by the
owner's decision of 2026-12-08, and has no file here.

**A release of one of the four is not finished until its file is in the
mirror.** For a filter:

```sh
gh release create ffmpeg-stemsplit-2.0.3 src/af_stemsplit.c -R NoMercy-CI-Mirrors/sources
```

For OmniDrive, `mirror-git-source.sh --upload omnidrive-<version>` with the
clone command of `scripts/56-omnidrive.sh`. A build of a version the mirror
does not have still works as long as Forgejo answers; it says in its log
which place served the file.

## What is not in the mirror

- The macOS SDK (`ffmpeg-darwin-*.dockerfile`). It is Apple's, and its
  licence does not allow passing it on; it still comes from the release it
  came from before.
- What package managers fetch: Ubuntu and Alpine packages, the Rust toolchain
  and crates, Meson from PyPI, and the base image of the Dockerfiles.
- Anything a library's own build system fetches while it builds (a Meson
  wrap, for example). Not looked into yet.
