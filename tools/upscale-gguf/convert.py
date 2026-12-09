#!/usr/bin/env python3
"""Official super-resolution weights, .pth -> GGUF, for the upscale filter (#107).

    convert.py <in.pth> <out.gguf> [--pair <wdn.pth>] [--f16]

Three networks, told apart by what is in the file:

    srvgg-compact-v1   Real-ESRGAN Compact (realesrgan/archs/srvgg_arch.py):
                       realesr-animevideov3, realesr-general-x4v3
    rrdbnet-v1         RRDBNet as Real-ESRGAN uses it (basicsr/archs/rrdbnet_arch.py):
                       RealESRGAN_x4plus, RealESRGAN_x2plus
    animesr-v2         AnimeSR's video network (animesr/archs/vsr_arch.py, MSRSWVSR):
                       AnimeSR_v2

Nothing in the weights is changed. Every tensor is copied bit for bit; a bias
and a PReLU slope get the shape (1, channels, 1, 1), so that ggml broadcasts
them over a picture. README.md has the keys and the names.

What is checked, all of it before anything is written:

  1. Every tensor of the file: its name, its shape and its type are the ones
     the network has, and the file holds nothing else.
  2. With spandrel, where spandrel knows the network (Compact and RRDBNet): it
     finds the same architecture, scale and size, and every tensor of the
     model it builds is a tensor of the file, bit for bit and in order. So a
     second reader, written by other people, agrees on what the file is.
     spandrel renames an RRDBNet's tensors; the GGUF keeps the file's names,
     which are the ones the filter asks for.
  3. After writing, the GGUF is read back with gguf-py: every key and every
     tensor is what went in.

The file is written by gguf-py. It stamps no date and no version, so the same
weights give the same bytes every time: nomercy-upscale-models pins the
SHA-256 of each model it releases, and this converter reproduces them
(selftest.sh).

--pair <wdn.pth> puts a second set of weights of the same Compact network
into the file: the weak-denoise twin (realesr-general-wdn-x4v3 beside
realesr-general-x4v3). Its tensors get the prefix "wdn." and the file the key
upscale.denoise_pair = 1. The filter's denoise option blends the two, as
Real-ESRGAN's own -dn does: 1 is <in.pth> as it is, 0 is <wdn.pth>.

--f16 stores the convolution kernels as F16. The filter refuses such a file
(F32 was measured to be needed for the picture to be PyTorch's); it exists
for the filter's own tests, which need a file to refuse.
"""
import hashlib
import os
import sys
from collections import namedtuple

import gguf
import numpy as np
import torch

ALIGN = 32

# One network, read and checked: its architecture, the GGUF keys after the two
# general ones, in order, and its tensors as (name in the GGUF, array), in the
# order of the network. `source` is the file's own tensors, in the file's
# order, for the comparison with spandrel.
Model = namedtuple("Model", "arch sha keys tensors source summary spandrel_id")


def die(msg):
    sys.exit("convert.py: " + msg)


def state_dict(src):
    """The file's SHA-256 and its tensors as numpy arrays, in the file's order."""
    sha = hashlib.sha256(open(src, "rb").read()).hexdigest()
    ckpt = torch.load(src, map_location="cpu", weights_only=True)
    for key in ("params_ema", "params"):
        if isinstance(ckpt, dict) and key in ckpt:
            ckpt = ckpt[key]
            break
    if not isinstance(ckpt, dict) or not ckpt or not all(isinstance(v, torch.Tensor) for v in ckpt.values()):
        die("%s: not a file of weights (a state dict, or one under 'params_ema' or 'params')" % src)
    return sha, {k: v.detach().cpu().numpy() for k, v in ckpt.items()}


def conv_pair(src, sd, name, in_ch, out_ch, f16):
    """The weight and the bias of one 3x3 convolution, checked, as two arrays."""
    w, b = sd.get(name + ".weight"), sd.get(name + ".bias")
    if w is None or w.shape != (out_ch, in_ch, 3, 3) or w.dtype != np.float32:
        die("%s: %s.weight is %s, expected (%d, %d, 3, 3) float32"
            % (src, name, "missing" if w is None else "%s %s" % (w.shape, w.dtype), out_ch, in_ch))
    if b is None or b.shape != (out_ch,) or b.dtype != np.float32:
        die("%s: %s.bias is %s, expected (%d,) float32"
            % (src, name, "missing" if b is None else "%s %s" % (b.shape, b.dtype), out_ch))
    # a bias as [1, 1, C, 1] in ggml, so that it broadcasts over [W, H, C, N]
    return (w.astype(np.float16) if f16 else w), b.reshape(1, out_ch, 1, 1)


# ---------------------------------------------------------------- Real-ESRGAN Compact

def read_compact(src, sha, sd, f16):
    if any(not k.startswith("body.") for k in sd):
        die("%s: not a SRVGGNetCompact state dict: keys are not body.0 .. body.N" % src)
    try:
        idx = sorted({int(k.split(".")[1]) for k in sd})
    except ValueError:
        die("%s: not a SRVGGNetCompact state dict: keys are not body.0 .. body.N" % src)
    if idx != list(range(len(idx))):
        die("%s: not a SRVGGNetCompact state dict: keys are not body.0 .. body.N" % src)
    if len(idx) % 2 == 0:
        die("%s: expected an odd number of body modules (conv, act, ..., conv), got %d" % (src, len(idx)))
    last = idx[-1]
    num_conv = (last - 2) // 2
    for i in (0, last):
        if "body.%d.weight" % i not in sd or sd["body.%d.weight" % i].ndim != 4:
            die("%s: body.%d.weight is not a convolution" % (src, i))
    num_feat = sd["body.0.weight"].shape[0]
    out_ch = sd["body.%d.weight" % last].shape[0]
    scale = int(round((out_ch / 3) ** 0.5))
    if 3 * scale * scale != out_ch:
        die("%s: the last conv has %d output channels, not 3 * scale^2" % (src, out_ch))

    tensors = []
    for i in idx:
        if i % 2 == 0:
            w, b = conv_pair(src, sd, "body.%d" % i, 3 if i == 0 else num_feat, out_ch if i == last else num_feat, f16)
            tensors.append(("conv.%d.weight" % (i // 2), w))
            tensors.append(("conv.%d.bias" % (i // 2), b))
        else:
            a = sd.get("body.%d.weight" % i)
            if a is None or a.shape != (num_feat,) or a.dtype != np.float32:
                die("%s: body.%d.weight is not a PReLU slope per channel, (%d,) float32" % (src, i, num_feat))
            if "body.%d.bias" % i in sd:
                die("%s: body.%d has a bias: not a PReLU" % (src, i))
            tensors.append(("prelu.%d.alpha" % (i // 2), a.reshape(1, num_feat, 1, 1)))
    expected = (num_conv + 2) * 2 + (num_conv + 1)
    if len(tensors) != expected or len(sd) != expected:
        die("%s: %d tensors (the file has %d), a network of %d convolutions has %d" % (src, len(tensors), len(sd), num_conv, expected))
    keys = [("upscale.arch", "srvgg-compact-v1"), ("upscale.scale", scale), ("upscale.num_feat", num_feat),
            ("upscale.num_conv", num_conv), ("upscale.act_type", "prelu"), ("upscale.receptive_radius", num_conv + 2),
            ("upscale.source_sha256", sha)]
    return Model("srvgg-compact-v1", sha, keys, tensors, list(sd.items()),
                 "scale %d, num_feat %d, num_conv %d" % (scale, num_feat, num_conv),
                 {"id": "Compact", "scale": scale, "num_feat": num_feat, "num_conv": num_conv})


# ---------------------------------------------------------------- RRDBNet

def rrdb_radius(num_block, unshuffle):
    """How far a pixel of the output sees, in input pixels, rounded up: one
    pixel a convolution at the network's own size (conv_first, fifteen a block,
    conv_body), then a half for conv_up1 after the first doubling and a quarter
    each for conv_up2, conv_hr and conv_last after the second."""
    quarters = 4 * (2 + 15 * num_block) + 2 + 3
    return unshuffle * ((quarters + 3) // 4)


# The overlap an RRDBNet's tiles get by default, in input pixels, by the
# model's unshuffle. The radius is exact and far too large to tile with (349
# pixels), but what is far away weighs little. Measured in PyTorch on the two
# official models: the middle of a frame computed from a piece of it with a
# margin, against the same middle from the whole frame. Largest difference, on
# a synthetic frame and on a real one:
#
#   RealESRGAN_x4plus   margin 32: 0.037   48: 0.013   64: 0.007   80: 0.0010   96: 0.0001
#   RealESRGAN_x2plus   margin 64: 0.069   96: 0.022  128: 0.012  160: 0.0047  192: 0.0003
#
# One step of an 8-bit picture is 0.0039. These are the smallest margins tried
# that stay under it on both frames.
RRDB_TILE_OVERLAP = {1: 80, 2: 192, 4: 384}


def read_rrdb(src, sha, sd, f16):
    first = sd["conv_first.weight"]
    if first.ndim != 4:
        die("%s: conv_first.weight is not a convolution" % src)
    num_feat = first.shape[0]
    unshuffle = int(round((first.shape[1] / 3) ** 0.5))
    if first.shape != (num_feat, 3 * unshuffle * unshuffle, 3, 3) or unshuffle not in (1, 2, 4):
        die("%s: conv_first.weight has shape %s, expected (num_feat, 3, 12 or 48, 3, 3)" % (src, first.shape))
    try:
        blocks = sorted({int(k.split(".")[1]) for k in sd if k.startswith("body.")})
    except ValueError:
        blocks = []
    if not blocks or blocks != list(range(len(blocks))) or "body.0.rdb1.conv1.weight" not in sd:
        die("%s: not an RRDBNet state dict: its blocks are not body.0 .. body.N" % src)
    num_block = len(blocks)
    num_grow = sd["body.0.rdb1.conv1.weight"].shape[0]

    # every convolution of the network: name, input channels, output channels
    convs = [("conv_first", 3 * unshuffle * unshuffle, num_feat)]
    for b in range(num_block):
        for r in (1, 2, 3):
            for c in (1, 2, 3, 4, 5):
                convs.append(("body.%d.rdb%d.conv%d" % (b, r, c), num_feat + (c - 1) * num_grow, num_grow if c < 5 else num_feat))
    for name in ("conv_body", "conv_up1", "conv_up2", "conv_hr"):
        convs.append((name, num_feat, num_feat))
    convs.append(("conv_last", num_feat, 3))

    tensors = []
    for name, ic, oc in convs:
        w, b = conv_pair(src, sd, name, ic, oc, f16)
        tensors.append((name + ".weight", w))
        tensors.append((name + ".bias", b))
    if len(sd) != len(tensors):
        die("%s: %d tensors, an RRDBNet of %d blocks has %d" % (src, len(sd), num_block, len(tensors)))
    scale = 4 // unshuffle
    keys = [("upscale.arch", "rrdbnet-v1"), ("upscale.scale", scale), ("upscale.num_feat", num_feat),
            ("upscale.num_block", num_block), ("upscale.num_grow_ch", num_grow), ("upscale.unshuffle", unshuffle),
            ("upscale.act_type", "leakyrelu-0.2"), ("upscale.receptive_radius", rrdb_radius(num_block, unshuffle)),
            ("upscale.tile_overlap", RRDB_TILE_OVERLAP[unshuffle]), ("upscale.source_sha256", sha)]
    return Model("rrdbnet-v1", sha, keys, tensors, list(sd.items()),
                 "scale %d, num_feat %d, num_block %d, num_grow_ch %d, unshuffle %d" % (scale, num_feat, num_block, num_grow, unshuffle),
                 {"id": "ESRGAN", "scale": scale, "num_feat": num_feat, "num_block": num_block, "unshuffle": unshuffle})


# ---------------------------------------------------------------- AnimeSR v2

# How far one step of AnimeSR v2 sees, in input pixels. Measured in PyTorch:
# the middle of a frame from a piece with a margin, with a state and a
# previous picture that are not zero, is off by 0.006 at a margin of 20 and by
# rounding alone (2e-7) from 24 on. A video in tiles with this overlap is the
# whole frame to rounding, frame after frame, as long as the state is kept
# for the whole frame and every tile is cut out of it.
ANIMESR_V2_RADIUS = 24


def read_animesr(src, sha, sd, f16):
    cell = "recurrent_cell."
    first = sd[cell + "conv_s1_first.0.weight"]
    if first.ndim != 4:
        die("%s: %sconv_s1_first.0.weight is not a convolution" % (src, cell))
    num_feat = first.shape[0]
    try:
        blocks = tuple(len({int(k.split(".")[2]) for k in sd if k.startswith(cell + "body_s%d_first." % s)}) for s in (1, 2, 4))
    except ValueError:
        die("%s: not an AnimeSR state dict: its blocks are not body_sN_first.0 .. .N" % src)
    netscale = 4
    in_ch = 9 + 3 * netscale * netscale + num_feat
    out_ch = num_feat + 3 * netscale * netscale

    # every convolution: name, input channels, output channels
    convs = [(cell + "conv_s1_first.0", in_ch, num_feat),
             (cell + "conv_s2_first.0", num_feat, num_feat),
             (cell + "conv_s4_first.0", num_feat, num_feat)]
    for s, n in zip((1, 2, 4), blocks):
        for b in range(n):
            convs.append((cell + "body_s%d_first.%d.conv1" % (s, b), num_feat, num_feat))
            convs.append((cell + "body_s%d_first.%d.conv2" % (s, b), num_feat, num_feat))
    convs.append((cell + "fusion.0", 3 * num_feat, 2 * out_ch))
    convs.append((cell + "fusion.2", 2 * out_ch, out_ch))

    tensors = []
    for name, ic, oc in convs:
        w, b = conv_pair(src, sd, name, ic, oc, f16)
        tensors.append((name + ".weight", w))
        tensors.append((name + ".bias", b))
    if len(sd) != len(tensors):
        die("%s: %d tensors, an AnimeSR network with %s blocks has %d" % (src, len(sd), blocks, len(tensors)))
    if blocks != (5, 3, 2):
        die("%s: blocks %s; the radius is only measured for AnimeSR v2's (5, 3, 2)" % (src, blocks))
    keys = [("upscale.arch", "animesr-v2"), ("upscale.scale", netscale), ("upscale.num_feat", num_feat),
            ("upscale.num_block_s1", blocks[0]), ("upscale.num_block_s2", blocks[1]), ("upscale.num_block_s4", blocks[2]),
            ("upscale.act_type", "leakyrelu-0.1"), ("upscale.receptive_radius", ANIMESR_V2_RADIUS),
            ("upscale.source_sha256", sha)]
    return Model("animesr-v2", sha, keys, tensors, list(sd.items()),
                 "scale %d, num_feat %d, blocks %d/%d/%d" % (netscale, num_feat, blocks[0], blocks[1], blocks[2]),
                 None)


def read_model(src, f16):
    """One .pth, read and checked (step 1)."""
    sha, sd = state_dict(src)
    if "recurrent_cell.conv_s1_first.0.weight" in sd:
        return read_animesr(src, sha, sd, f16)
    if "conv_first.weight" in sd:
        return read_rrdb(src, sha, sd, f16)
    return read_compact(src, sha, sd, f16)


# ---------------------------------------------------------------- spandrel

def spandrel_agrees(src, model):
    """Step 2. Returns the line to print; ends the run on any disagreement."""
    import spandrel

    try:
        desc = spandrel.ModelLoader(device="cpu").load_from_file(src)
    except spandrel.UnsupportedModelError:
        if model.spandrel_id is not None:
            die("%s: spandrel does not know this file, and it knows %s" % (src, model.spandrel_id["id"]))
        return "spandrel has no %s: checked by this converter alone" % model.arch
    want = model.spandrel_id
    if want is None:
        die("%s: spandrel reads this as %s, which this converter has no comparison for yet" % (src, desc.architecture.id))
    if desc.architecture.id != want["id"]:
        die("%s: spandrel finds the architecture %s, this converter %s" % (src, desc.architecture.id, want["id"]))
    if desc.scale != want["scale"] or desc.input_channels != 3 or desc.output_channels != 3:
        die("%s: spandrel finds scale %d and %d -> %d channels, this converter scale %d and 3 -> 3"
            % (src, desc.scale, desc.input_channels, desc.output_channels, want["scale"]))
    if "%dnf" % want["num_feat"] not in desc.tags:
        die("%s: spandrel's tags %s do not name %d features" % (src, desc.tags, want["num_feat"]))
    if want["id"] == "Compact" and "%dnc" % want["num_conv"] not in desc.tags:
        die("%s: spandrel's tags %s do not name %d convolutions" % (src, desc.tags, want["num_conv"]))
    if want["id"] == "ESRGAN":
        if "%dnb" % want["num_block"] not in desc.tags:
            die("%s: spandrel's tags %s do not name %d blocks" % (src, desc.tags, want["num_block"]))
        if (getattr(desc.model, "shuffle_factor", None) or 1) != want["unshuffle"]:
            die("%s: spandrel finds an unshuffle of %s, this converter %d"
                % (src, getattr(desc.model, "shuffle_factor", None), want["unshuffle"]))
    theirs = list(desc.model.state_dict().items())
    if len(theirs) != len(model.source):
        die("%s: spandrel's model has %d tensors, the file %d" % (src, len(theirs), len(model.source)))
    renamed = 0
    for (their_name, their), (name, ours) in zip(theirs, model.source):
        their = their.detach().cpu().numpy()
        if their.shape != ours.shape or their.dtype != ours.dtype or their.tobytes() != ours.tobytes():
            die("%s: spandrel's %s is not the file's %s, bit for bit" % (src, their_name, name))
        renamed += their_name != name
    return "spandrel %s agrees: %s, scale %d, %d tensors bit for bit%s" % (
        spandrel.__version__, desc.architecture.id, desc.scale, len(theirs),
        " (it renames %d of them; the GGUF keeps the file's names)" % renamed if renamed else "")


# ---------------------------------------------------------------- writing and reading back

def write_gguf(dst, keys, tensors):
    w = gguf.GGUFWriter(dst, "upscale")
    w.add_custom_alignment(ALIGN)
    for key, value in keys:
        if isinstance(value, str):
            w.add_string(key, value)
        else:
            w.add_uint32(key, value)
    for name, arr in tensors:
        w.add_tensor(name, np.ascontiguousarray(arr))
    w.write_header_to_file()
    w.write_kv_data_to_file()
    w.write_tensors_to_file()
    w.close()


def read_back(dst, keys, tensors):
    """Step 3: the file as gguf-py reads it is what went in."""
    r = gguf.GGUFReader(dst)
    want = [("general.architecture", "upscale"), ("general.alignment", ALIGN)] + keys
    have = [(name, field) for name, field in r.fields.items() if not name.startswith("GGUF.")]
    if [n for n, _ in have] != [k for k, _ in want]:
        die("%s: read back, the keys are %s" % (dst, [n for n, _ in have]))
    for (name, field), (_, value) in zip(have, want):
        got = field.contents()
        if got != value:
            die("%s: read back, %s is %r and not %r" % (dst, name, got, value))
    if len(r.tensors) != len(tensors):
        die("%s: read back, %d tensors and not %d" % (dst, len(r.tensors), len(tensors)))
    for t, (name, arr) in zip(r.tensors, tensors):
        # ggml's order of dimensions is the reverse of numpy's
        if t.name != name or list(t.shape) != list(reversed(arr.shape)) or t.data.dtype != arr.dtype \
                or t.data.tobytes() != np.ascontiguousarray(arr).tobytes():
            die("%s: read back, the tensor %s is not what was written" % (dst, name))


def main():
    args, pair, f16 = [], None, False
    argv = sys.argv[1:]
    while argv:
        a = argv.pop(0)
        if a == "--f16":
            f16 = True
        elif a == "--pair" and argv:
            pair = argv.pop(0)
        elif a.startswith("--"):
            sys.exit(__doc__)
        else:
            args.append(a)
    if len(args) != 2:
        sys.exit(__doc__)
    src, dst = args

    # --- read and check everything before writing anything -----------------
    model = read_model(src, f16)
    keys, tensors = list(model.keys), list(model.tensors)
    notes = [spandrel_agrees(src, model)]
    if pair:
        if model.arch != "srvgg-compact-v1":
            die("--pair is for Real-ESRGAN Compact models; %s is %s" % (src, model.arch))
        twin = read_model(pair, f16)
        if twin.arch != model.arch or twin.summary != model.summary:
            die("%s and %s are not the same network: %s (%s) and %s (%s)"
                % (src, pair, model.arch, model.summary, twin.arch, twin.summary))
        for (name, a), (twin_name, b) in zip(tensors, twin.tensors):
            if name != twin_name or a.shape != b.shape:
                die("%s and %s are not the same network: %s %s and %s %s" % (src, pair, name, a.shape, twin_name, b.shape))
        if twin.sha == model.sha:
            die("%s and %s are the same file: a pair is two different sets of weights" % (src, pair))
        notes.append("the pair: " + spandrel_agrees(pair, twin))
        tensors += [("wdn." + name, arr) for name, arr in twin.tensors]
        keys += [("upscale.denoise_pair", 1), ("upscale.pair_sha256", twin.sha)]

    # --- write beside the target and move it there when it reads back right
    part = dst + ".part"
    try:
        write_gguf(part, keys, tensors)
        read_back(part, keys, tensors)
        os.replace(part, dst)
    finally:
        if os.path.exists(part):
            os.remove(part)

    print("%s: %s, %s, %d tensors, %d parameters, kernels %s, source sha256 %s%s"
          % (dst, model.arch, model.summary, len(tensors), sum(int(np.prod(a.shape)) for _, a in tensors),
             "F16" if f16 else "F32", model.sha[:16], ", denoise pair with sha256 %s" % twin.sha[:16] if pair else ""))
    for note in notes:
        print("  " + note)
    print("  sha256 %s" % hashlib.sha256(open(dst, "rb").read()).hexdigest())


if __name__ == "__main__":
    main()
