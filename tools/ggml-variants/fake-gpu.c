/* A fake GPU for the tests of this directory: a ggml device of type GPU that is
 * the CPU underneath. It gives the layer (scripts/includes/ggml_cpu_dispatch.c)
 * and a filter something to start on a machine without a GPU, and it does the
 * two things a real GPU does too seldom to test:
 *
 *   - it does not start when asked not to, so that the caller of
 *     nm_ggml_backend_init(1, n) is handed the CPU instead (#151);
 *   - every time it is started it looks for the three variables ggml's Vulkan
 *     backend reads at that moment (#148) and says which were there, so a test
 *     can compare what a device read with what nm_ggml_vk_path() reports.
 *
 * It exists only when the environment variable NM_FAKE_GPU is set:
 *
 *   ok                   a GPU that starts
 *   init-fails           a GPU that is listed and does not start:
 *                        ggml_backend_dev_init() gives NULL
 *   init-fails-after=N   it starts N times in this process and not again. With
 *                        N=1 that is a GPU that was there for the layer's
 *                        discovery, where the discovery opens it in this
 *                        process (no probe child: Windows, a build without the
 *                        Vulkan guard, NOMERCY_VK_ICD_GUARD=0), and is gone
 *                        when the filter asks for its backend.
 *
 * The idea is the fake GPU of the upscale filter's own tests. Like that one it
 * is built on ggml's internal backend interface (ggml-backend-impl.h, in
 * ggml/src of whisper.cpp v1.9.6, ggml 1.0.0), which is why it is a test tool
 * and never part of a build.
 *
 * Two ways in:
 *   nm_fake_gpu_register()   called by a test program, BEFORE its first call
 *                            into the layer, so that the discovery sees it.
 *   -DNM_FAKE_GPU_AUTO       the same call from a constructor, for a program
 *                            that cannot be made to call it: an ffmpeg with
 *                            this object on its link line.
 *
 * Registering builds ggml's registry, which the layer wants to do first on a
 * build with the real Vulkan backend. Link this only where that backend is not
 * linked.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <ggml.h>
#include <ggml-backend.h>
#include <ggml-cpu.h>
#include <ggml-backend-impl.h>

void nm_fake_gpu_register(void);
int nm_fake_gpu_starts(void);
int nm_fake_gpu_read_at_start(void);

static struct {
    int registered;
    int good_starts;        /* the starts that succeed; -1: all of them */
    int starts;             /* how often the device was asked to start */
    int read_at_start;      /* the variables that were there the last time */
    ggml_backend_dev_t cpu;
} fake;

static struct ggml_backend_reg fake_reg;
static struct ggml_backend_device fake_dev;

/* Not the CPU backend's guid, so that ggml_backend_is_cpu() says no for the
 * fake GPU's backend, as it does for a real GPU's. */
static ggml_guid fake_guid = { 0x4e, 0x4d, 0x66, 0x61, 0x6b, 0x65, 0x67, 0x70, 0x75, 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06 };

/* Bit 0, 1, 2 for the three variables, in this order. */
static const char *const fake_vars[] = {
    "GGML_VK_DISABLE_COOPMAT", "GGML_VK_DISABLE_COOPMAT2", "GGML_VK_DISABLE_F16",
};

static ggml_backend_t fake_init_backend(ggml_backend_dev_t dev, const char *params)
{
    ggml_backend_t backend;
    int i, fails;

    (void) params;
    fake.starts++;
    fails = fake.good_starts >= 0 && fake.starts > fake.good_starts;
    fake.read_at_start = 0;
    for (i = 0; i < 3; i++)
        if (getenv(fake_vars[i]))
            fake.read_at_start |= 1 << i;
    fprintf(stderr, "fake-gpu: start %d: GGML_VK_DISABLE_COOPMAT %s, GGML_VK_DISABLE_COOPMAT2 %s, GGML_VK_DISABLE_F16 %s%s\n",
            fake.starts,
            fake.read_at_start & 1 ? "set" : "unset", fake.read_at_start & 2 ? "set" : "unset",
            fake.read_at_start & 4 ? "set" : "unset", fails ? "; it does not start" : "");
    if (fails || !(backend = ggml_backend_cpu_init()))
        return NULL;
    backend->guid = &fake_guid;
    backend->device = dev;
    return backend;
}

static const char *fake_dev_name(ggml_backend_dev_t dev)        { (void) dev; return "Fake0"; }
static const char *fake_dev_description(ggml_backend_dev_t dev) { (void) dev; return "fake GPU"; }
static enum ggml_backend_dev_type fake_dev_type(ggml_backend_dev_t dev) { (void) dev; return GGML_BACKEND_DEVICE_TYPE_GPU; }

static void fake_dev_memory(ggml_backend_dev_t dev, size_t *free, size_t *total)
{
    (void) dev;
    *free = *total = 0;
}

static void fake_dev_props(ggml_backend_dev_t dev, struct ggml_backend_dev_props *props)
{
    memset(props, 0, sizeof(*props));
    props->name        = fake_dev_name(dev);
    props->description = fake_dev_description(dev);
    props->type        = fake_dev_type(dev);
}

static ggml_backend_buffer_type_t fake_dev_buffer_type(ggml_backend_dev_t dev)
{
    (void) dev;
    return ggml_backend_dev_buffer_type(fake.cpu);
}

static bool fake_dev_supports_op(ggml_backend_dev_t dev, const struct ggml_tensor *op)
{
    (void) dev;
    return ggml_backend_dev_supports_op(fake.cpu, op);
}

static bool fake_dev_supports_buft(ggml_backend_dev_t dev, ggml_backend_buffer_type_t buft)
{
    (void) dev;
    return ggml_backend_dev_supports_buft(fake.cpu, buft);
}

static bool fake_dev_offload_op(ggml_backend_dev_t dev, const struct ggml_tensor *op)
{
    (void) dev;
    (void) op;
    return false;
}

static const char *fake_reg_name(ggml_backend_reg_t reg)    { (void) reg; return "Fake"; }
static size_t fake_reg_device_count(ggml_backend_reg_t reg) { (void) reg; return 1; }
static ggml_backend_dev_t fake_reg_device(ggml_backend_reg_t reg, size_t index) { (void) reg; return index == 0 ? &fake_dev : NULL; }
static void *fake_reg_proc_address(ggml_backend_reg_t reg, const char *name)    { (void) reg; (void) name; return NULL; }

void nm_fake_gpu_register(void)
{
    const char *mode = getenv("NM_FAKE_GPU");

    if (!mode || !mode[0] || fake.registered)
        return;
    fake.good_starts = -1;
    if (!strcmp(mode, "init-fails")) {
        fake.good_starts = 0;
    } else if (!strncmp(mode, "init-fails-after=", 17)) {
        fake.good_starts = atoi(mode + 17);
    } else if (strcmp(mode, "ok")) {
        fprintf(stderr, "fake-gpu: NM_FAKE_GPU=%s is not ok, init-fails or init-fails-after=N\n", mode);
        exit(2);
    }
    if (!(fake.cpu = ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_CPU))) {
        fprintf(stderr, "fake-gpu: no CPU device to build the fake GPU on\n");
        exit(2);
    }

    fake_reg.api_version            = GGML_BACKEND_API_VERSION;
    fake_reg.iface.get_name         = fake_reg_name;
    fake_reg.iface.get_device_count = fake_reg_device_count;
    fake_reg.iface.get_device       = fake_reg_device;
    fake_reg.iface.get_proc_address = fake_reg_proc_address;

    fake_dev.reg                    = &fake_reg;
    fake_dev.iface.get_name         = fake_dev_name;
    fake_dev.iface.get_description  = fake_dev_description;
    fake_dev.iface.get_memory       = fake_dev_memory;
    fake_dev.iface.get_type         = fake_dev_type;
    fake_dev.iface.get_props        = fake_dev_props;
    fake_dev.iface.init_backend     = fake_init_backend;
    fake_dev.iface.get_buffer_type  = fake_dev_buffer_type;
    fake_dev.iface.supports_op      = fake_dev_supports_op;
    fake_dev.iface.supports_buft    = fake_dev_supports_buft;
    fake_dev.iface.offload_op       = fake_dev_offload_op;

    ggml_backend_register(&fake_reg);
    fake.registered = 1;
}

/* How often the device was asked to start in THIS process. The layer's probe
 * child starts it too, and that count dies with the child. */
int nm_fake_gpu_starts(void)
{
    return fake.starts;
}

/* The variables that were in the environment at the last start: bit 0
 * GGML_VK_DISABLE_COOPMAT, bit 1 GGML_VK_DISABLE_COOPMAT2, bit 2
 * GGML_VK_DISABLE_F16. */
int nm_fake_gpu_read_at_start(void)
{
    return fake.read_at_start;
}

#ifdef NM_FAKE_GPU_AUTO
__attribute__((constructor)) static void nm_fake_gpu_auto(void)
{
    nm_fake_gpu_register();
}
#endif
