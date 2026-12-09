# upscale-gguf

Converts the official weights of [Real-ESRGAN](https://github.com/xinntao/Real-ESRGAN) (BSD 3-Clause) and of
[AnimeSR](https://github.com/TencentARC/AnimeSR) (Apache 2.0) into the GGUF files the `upscale` FFmpeg video filter
loads (nomercy-ffmpeg #107).

**The `.gguf` output is a release asset of
[nomercy-upscale-models](https://github.com/NoMercy-Entertainment/nomercy-upscale-models). It is never committed to
this repository** and never shipped in a platform tarball.

## What is converted

| Weights | Architecture in the file | Model file |
|---|---|---|
| `realesr-animevideov3.pth` | `srvgg-compact-v1`: 16 + 2 convolutions of 64 channels, PReLU, pixel shuffle, x4 | `realesr-animevideov3.gguf` |
| `realesr-general-x4v3.pth` with `realesr-general-wdn-x4v3.pth` (`--pair`) | `srvgg-compact-v1`: 32 + 2 convolutions, x4, with its weak-denoise twin | `realesr-general-x4v3.gguf` |
| `RealESRGAN_x4plus.pth` | `rrdbnet-v1`: 23 blocks of three residual dense blocks, x4 | `RealESRGAN_x4plus.gguf` |
| `RealESRGAN_x2plus.pth` | `rrdbnet-v1`: the same network after a 2x2 pixel unshuffle, x2 | `RealESRGAN_x2plus.gguf` |
| `AnimeSR_v2.pth` | `animesr-v2`: AnimeSR's video network (MSRSWVSR), residual blocks at three sizes, x4 | `AnimeSR_v2.gguf` |

- **Nothing in the weights is changed.** Every tensor is copied bit for bit, as F32. A bias and a PReLU slope are
  stored in the shape `(1, channels, 1, 1)` instead of `(channels)`, so that ggml broadcasts them over a picture.
- Shapes are torch's row-major layout handed to the gguf writer, which records them in ggml's `ne` order (innermost
  first): a convolution `[out, in, 3, 3]` is `ne [3, 3, in, out]`. The filter's graph uses them in
  `ggml_conv_2d_direct` without transposes.
- F16 kernels are not used: the picture has to be PyTorch's, and that was measured to need F32. `--f16` writes them
  all the same, for the filter's own tests, which need a file the filter refuses.

Tensor names: a Compact model's are `conv.{i}.{weight,bias}` and `prelu.{i}.alpha` (the file calls all of them
`body.{n}`); a pair's second set has the prefix `wdn.`. An RRDBNet and AnimeSR keep the names of the official file
(`conv_first.weight`, `body.{b}.rdb{r}.conv{c}.weight`, `recurrent_cell.fusion.0.weight`, and so on).

Metadata, in this order: `general.architecture = "upscale"`, `general.alignment = 32`, `upscale.arch`,
`upscale.scale`, `upscale.num_feat`, then what the architecture has (`upscale.num_conv`; or `upscale.num_block`,
`upscale.num_grow_ch`, `upscale.unshuffle`; or `upscale.num_block_s1/s2/s4`), `upscale.act_type`,
`upscale.receptive_radius` (how far one output pixel sees, in input pixels), for an RRDBNet `upscale.tile_overlap`
(the overlap at which a tile's edge stays under one step of an 8-bit picture), `upscale.source_sha256` (the SHA-256
of the `.pth`), and for a pair `upscale.denoise_pair = 1` and `upscale.pair_sha256`.

## What it checks

All of it before a file exists under the name asked for:

1. **Every tensor of the weights**: its name, shape and type are the ones the network has, and the file holds
   nothing else.
2. **spandrel agrees**, where spandrel knows the network (Compact and RRDBNet): it finds the same architecture,
   scale and size, and every tensor of the model it builds is a tensor of the file, bit for bit and in order.
   spandrel 0.4.2 renames all 702 tensors of an RRDBNet (to the names of the older ESRGAN code); the GGUF keeps the
   file's names, which the filter asks for. spandrel has no AnimeSR, and the converter says so.
3. **The GGUF read back** with gguf-py: every key and every tensor is what went in.

## The bytes are the released ones

gguf-py stamps no date and no version into a file, and the converter adds none. The same weights give the same
bytes every time, and they are the bytes of the models that are released: `build.sh` of nomercy-upscale-models pins
a SHA-256 for each model, and `selftest.sh` holds the same five.

That matters because those models were first made with another converter, one that writes the GGUF by hand and
needs PyTorch alone (`spike/convert.py` of the filter's repository, kept as a copy in the models repository). This
one replaces it without changing a single released file.

## Build and run

```bash
docker build -t upscale-gguf tools/upscale-gguf

docker run --rm -v /path/to/weights:/weights:ro -v /path/to/out:/out upscale-gguf \
    /weights/realesr-general-x4v3.pth /out/realesr-general-x4v3.gguf --pair /weights/realesr-general-wdn-x4v3.pth
```

Without Docker: `pip install -r requirements.txt` (the CPU build of PyTorch is enough), then
`python -I convert.py <in.pth> <out.gguf> [--pair <wdn.pth>]`.

## Tests

```bash
selftest.sh <weights dir> [work dir] [fixtures dir]
```

- From the six official weight files (as `build.sh` of nomercy-upscale-models downloads them) it makes the five
  models and compares each with the released SHA-256; converts one a second time; and feeds the converter six things
  it has to refuse.
- With `[fixtures dir]`, the unpacked `test-fixtures-<date>` package of nomercy-upscale-models: `reference.py`
  computes the pictures of the tests' frames with **spandrel's** implementation of each network, and each has to be
  the picture in the package. The filter's tests compare the filter with those pictures, which were made by network
  code of the filter's own repository; here a second implementation, written by other people, gives the same
  pictures. That is the golden file of the plan.

Measured on 2026-12-09 with the versions in `requirements.txt`, on Linux x86-64: all 18 checks pass, the five
models are the released ones byte for byte, and spandrel's five pictures differ from the package's by exactly 0.
The same on that day in the Docker image, built from this folder's `Dockerfile` (PyTorch 2.13.0, torchvision
0.28.0, numpy 2.5.1): the 18 checks pass inside it, and a model converted through the image's entry point has the
released SHA-256.

Not done here: the release workflow of nomercy-upscale-models still uses its own copy of the first converter.
