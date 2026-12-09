#!/bin/bash
# The converter against the models that are released: from the six official
# weight files it must make the five GGUF files of nomercy-upscale-models,
# byte for byte, and it must refuse what is not a model.
#
#   selftest.sh <weights dir> [work dir] [fixtures dir]
#
# <weights dir> holds the official files, as build.sh of
# nomercy-upscale-models downloads them (its work/weights):
#   realesr-animevideov3.pth  realesr-general-x4v3.pth  realesr-general-wdn-x4v3.pth
#   RealESRGAN_x4plus.pth     RealESRGAN_x2plus.pth     AnimeSR_v2.pth
#
# The SHA-256 of each model is the one build.sh of nomercy-upscale-models
# pins, and the one its releases carry. A converter that gives other bytes
# would change every released model: this test is what says it does not.
#
# [fixtures dir] is the unpacked package of the filter's test files
# (test-fixtures-<date> of nomercy-upscale-models). With it, reference.py
# makes the pictures of the tests' frames with spandrel's networks, and each
# must be the picture in the package: the one the filter's tests compare the
# filter with.
#
# PYTHON names the interpreter (python3 unless set); it needs what
# requirements.txt lists.
set -u
[ $# -ge 1 ] || { echo "usage: selftest.sh <weights dir> [work dir] [fixtures dir]"; exit 1; }
here="$(cd "$(dirname "$0")" && pwd)"
weights="$(cd "$1" && pwd)" || exit 1
work="${2:-$(mktemp -d)}"
mkdir -p "$work" || exit 1
fixtures="${3:-}"
py="${PYTHON:-python3}"
fails=0
ok()  { echo "ok    $1"; }
bad() { echo "FAIL  $1"; [ $# -gt 1 ] && echo "      $2"; fails=$((fails + 1)); }
sha() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

for f in realesr-animevideov3 realesr-general-x4v3 realesr-general-wdn-x4v3 RealESRGAN_x4plus RealESRGAN_x2plus AnimeSR_v2; do
    [ -s "$weights/$f.pth" ] || { echo "selftest.sh: there is no $weights/$f.pth"; exit 1; }
done

# released <model> <sha256> <converter arguments after the output file...>
released() {
    local name="$1" want="$2" got
    shift 2
    rm -f "$work/$name.gguf"
    if ! "$py" -I "$here/convert.py" "$weights/$name.pth" "$work/$name.gguf" "$@" >"$work/$name.log" 2>&1; then
        bad "$name.gguf is made" "$(tail -n 2 "$work/$name.log")"
        return
    fi
    got="$(sha "$work/$name.gguf")"
    if [ "$got" = "$want" ]; then
        ok "$name.gguf has the bytes of the released model ($(grep -m1 'spandrel' "$work/$name.log" | sed 's/^ *//'))"
    else
        bad "$name.gguf has the bytes of the released model" "sha256 $got, released $want"
    fi
}
released realesr-animevideov3 d2f6f7aae29093ffc48fac93f990c2fb323715b85aab5cc71b05775f47a95d0f
released realesr-general-x4v3 aa4ac4acc20edb2cd937c2416387d90b85f184772a3904e7c346b5bb26954ac2 --pair "$weights/realesr-general-wdn-x4v3.pth"
released RealESRGAN_x4plus    29adef275e014db8b7039028ad86a283bacab5f1f0de3b18282a4dff192b59de
released RealESRGAN_x2plus    1b9f5b856ebe4382ea111a9cdc37267b6cbc328d0726606f2f55f1fd1c6a8d2b
released AnimeSR_v2           93a33094125e970244ffd08c03dfec79d25375d0c88a545948be1de7ae47bc7d

name="a second conversion gives the same bytes"
"$py" -I "$here/convert.py" "$weights/AnimeSR_v2.pth" "$work/again.gguf" >/dev/null 2>&1
if cmp -s "$work/again.gguf" "$work/AnimeSR_v2.gguf"; then ok "$name"; else bad "$name"; fi

# refused <test name> <text> <converter arguments...>: fails, says <text>, and leaves no file
refused() {
    local name="$1" text="$2" out
    shift 2
    rm -f "$work/refused.gguf" "$work/refused.gguf.part"
    if out="$("$py" -I "$here/convert.py" "$@" 2>&1)"; then
        bad "$name" "it exited 0"
    elif [ -e "$work/refused.gguf" ] || [ -e "$work/refused.gguf.part" ]; then
        bad "$name" "it left a file behind"
    elif ! echo "$out" | grep -qF -- "$text"; then
        bad "$name" "it did not say '$text': $(echo "$out" | tail -n 2)"
    else
        ok "$name"
    fi
}
refused "a pair of one file with itself is refused" "are the same file" \
    "$weights/realesr-general-x4v3.pth" "$work/refused.gguf" --pair "$weights/realesr-general-x4v3.pth"
refused "a pair of two different networks is refused" "are not the same network" \
    "$weights/realesr-general-x4v3.pth" "$work/refused.gguf" --pair "$weights/realesr-animevideov3.pth"
refused "--pair on an RRDBNet is refused" "--pair is for Real-ESRGAN Compact models" \
    "$weights/RealESRGAN_x4plus.pth" "$work/refused.gguf" --pair "$weights/RealESRGAN_x2plus.pth"

# A network with one tensor too many: the weights of the animation model and
# a tensor that does not belong to it.
"$py" -I - "$weights/realesr-animevideov3.pth" "$work/extra.pth" <<'EOF'
import sys, torch
ckpt = torch.load(sys.argv[1], map_location="cpu", weights_only=True)
ckpt["params"]["body.33.bias"] = torch.zeros(64)
torch.save(ckpt, sys.argv[2])
EOF
refused "a file with a tensor the network does not have is refused" "has a bias: not a PReLU" \
    "$work/extra.pth" "$work/refused.gguf"

# A convolution of another size.
"$py" -I - "$weights/realesr-animevideov3.pth" "$work/shape.pth" <<'EOF'
import sys, torch
ckpt = torch.load(sys.argv[1], map_location="cpu", weights_only=True)
ckpt["params"]["body.4.weight"] = torch.zeros(64, 64, 5, 5)
torch.save(ckpt, sys.argv[2])
EOF
refused "a convolution of the wrong shape is refused, by name" "body.4.weight is (64, 64, 5, 5)" \
    "$work/shape.pth" "$work/refused.gguf"

echo "this is not a model" >"$work/text.pth"
name="a file that is not weights is refused"
rm -f "$work/refused.gguf"
if "$py" -I "$here/convert.py" "$work/text.pth" "$work/refused.gguf" >/dev/null 2>&1; then
    bad "$name" "it exited 0"
elif [ -e "$work/refused.gguf" ]; then
    bad "$name" "it left a file behind"
else
    ok "$name"
fi

# golden <model> <frame> <W> <H> <picture in the package>
golden() {
    local name="$1: spandrel's picture of $2 is the one in the tests' package ($5)" msg
    if ! "$py" -I "$here/reference.py" run "$weights/$1.pth" "$fixtures/$2" "$3" "$4" "$work/golden.gbr" >"$work/golden.log" 2>&1; then
        bad "$name" "$(tail -n 2 "$work/golden.log")"
    elif msg="$("$py" -I "$here/reference.py" compare "$work/golden.gbr" "$fixtures/$5" 1e-4 2>&1)"; then
        ok "$name ($msg)"
    else
        bad "$name" "$msg"
    fi
}
if [ -n "$fixtures" ]; then
    [ -s "$fixtures/f1.gbr" ] && [ -s "$fixtures/r1.gbr" ] || { echo "selftest.sh: $fixtures is not the tests' package: no f1.gbr and r1.gbr"; exit 1; }
    golden realesr-animevideov3 f1.gbr 160 120 ref-realesr-animevideov3.gbr
    golden realesr-general-x4v3 f1.gbr 160 120 ref-realesr-general-x4v3.gbr
    golden RealESRGAN_x4plus r1.gbr 64 48 ref-RealESRGAN_x4plus.gbr
    golden RealESRGAN_x2plus r1.gbr 64 48 ref-RealESRGAN_x2plus.gbr
    golden RealESRGAN_x2plus rodd.gbr 63 47 ref-rodd-RealESRGAN_x2plus.gbr
    name="AnimeSR_v2: reference.py says that spandrel does not know it"
    "$py" -I "$here/reference.py" run "$weights/AnimeSR_v2.pth" "$fixtures/f1.gbr" 160 120 "$work/golden.gbr" >"$work/golden.log" 2>&1
    if [ $? -eq 2 ] && grep -qF "does not know the network" "$work/golden.log"; then ok "$name"; else bad "$name" "$(tail -n 2 "$work/golden.log")"; fi
else
    echo "skip  the pictures: no fixtures dir given"
fi

echo
if [ "$fails" -eq 0 ]; then echo "upscale-gguf: all passed"; else echo "upscale-gguf: $fails failed"; fi
exit "$((fails > 0))"
