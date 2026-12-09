# tools/upscale-gguf/Dockerfile
#
# Dockerised converter for the models of the upscale filter (#107): official
# .pth weights in, the GGUF the filter loads out. No weights are in the
# image: they are mounted, because nomercy-upscale-models' build.sh downloads
# and checks them by SHA-256 itself.
#
#   docker build -t upscale-gguf tools/upscale-gguf
#   docker run --rm -v /path/to/weights:/weights:ro -v /path/to/out:/out upscale-gguf \
#       /weights/realesr-animevideov3.pth /out/realesr-animevideov3.gguf
#   docker run --rm -v /path/to/weights:/weights:ro --entrypoint bash upscale-gguf \
#       /work/selftest.sh /weights
#
# torchvision and pillow are here for spandrel alone, which imports them when
# it loads; the converter uses neither.
FROM python:3.12-slim

WORKDIR /work
COPY requirements.txt /work/requirements.txt
RUN pip install --no-cache-dir --extra-index-url https://download.pytorch.org/whl/cpu -r /work/requirements.txt

COPY convert.py reference.py selftest.sh /work/

ENTRYPOINT ["python", "-I", "/work/convert.py"]
