#!/usr/bin/env python3
"""The picture a network makes of one frame, computed by spandrel's own
implementation of that network: the golden file of issue #107.

    reference.py run <model.pth> <in.gbr> <W> <H> <out.gbr>
    reference.py compare <a.gbr> <b.gbr> <tolerance>

The upscale filter's tests compare the filter's output with pictures PyTorch
made of the same frames (the package test-fixtures-<date> of
nomercy-upscale-models). Those pictures come from network code written in the
filter's own repository. This makes them a second time, with spandrel's
networks, which other people wrote: where the two agree, a test that compares
against them is not a test against one reading of the paper.

A frame is raw planar float, little-endian, the planes in the order G, B, R:
what FFmpeg calls gbrpf32le, and what the tests' files are. The output is the
network's, not clipped to 0..1.

For the networks spandrel knows (Real-ESRGAN Compact, RRDBNet). It does not
know AnimeSR; reference.py says so and exits 2.
"""
import sys
import warnings

import numpy as np
import torch


def run(model, src, w, h, dst):
    warnings.filterwarnings("ignore")
    import spandrel

    try:
        desc = spandrel.ModelLoader(device="cpu").load_from_file(model)
    except spandrel.UnsupportedModelError:
        print("reference.py: spandrel %s does not know the network of %s" % (spandrel.__version__, model))
        sys.exit(2)
    gbr = np.fromfile(src, "<f4")
    if gbr.size != 3 * w * h:
        sys.exit("reference.py: %s has %d values, a %dx%d frame has %d" % (src, gbr.size, w, h, 3 * w * h))
    g, b, r = gbr.reshape(3, h, w)
    x = torch.from_numpy(np.stack([r, g, b])[None].copy())
    desc.model.eval()
    with torch.no_grad():
        y = desc.model(x)[0].numpy()
    np.stack([y[1], y[2], y[0]]).astype("<f4").tofile(dst)
    print("%s: %s (%s), %dx%d -> %dx%d, spandrel %s"
          % (dst, desc.architecture.id, ", ".join(desc.tags), w, h, y.shape[2], y.shape[1], spandrel.__version__))


def compare(a, b, tolerance):
    x, y = np.fromfile(a, "<f4").astype(np.float64), np.fromfile(b, "<f4").astype(np.float64)
    if x.shape != y.shape:
        sys.exit("reference.py: sizes differ: %d and %d values" % (x.size, y.size))
    d = float(np.abs(x - y).max())
    print("largest difference %.3e, allowed %.1e" % (d, tolerance))
    sys.exit(0 if d <= tolerance else 1)


def main():
    a = sys.argv[1:]
    if len(a) == 6 and a[0] == "run":
        run(a[1], a[2], int(a[3]), int(a[4]), a[5])
    elif len(a) == 4 and a[0] == "compare":
        compare(a[1], a[2], float(a[3]))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
