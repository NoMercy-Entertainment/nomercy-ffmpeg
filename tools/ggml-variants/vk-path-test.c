/* The Vulkan path switch of the nm_ggml layer (#148): nm_ggml_vk_request() and
 * nm_ggml_vk_path(), against the layer's own code
 * (scripts/includes/ggml_cpu_dispatch.c), one case per process because the
 * choice is made once per process.
 *
 *   vk-path-test none            no request at all
 *   vk-path-test early <flags>   the request comes before the first
 *                                nm_ggml_gpu_usable(): it has to be granted
 *   vk-path-test late <flags>    the request comes after it: it is too late
 *   vk-path-test twice           two requests add up, and a third one that
 *                                comes too late for what is in force already
 *                                is still answered yes
 *   vk-path-test threads         eight threads ask while the main thread makes
 *                                the choice final
 *   vk-path-test behind <flags>  what the layer cannot hold against: after
 *                                the choice is final this program sets the
 *                                variables itself, as a filter did before
 *                                #148. The layer's answer stays what it was,
 *                                and a device that starts now reads something
 *                                else. Also the proof that ggml's listing line
 *                                is not the device's choice.
 *
 * <flags> is coopmat, f16 or coopmat+f16. Every case checks what it can know
 * without a GPU: the return value, the three variables before and after (a
 * variable the caller already had in the environment keeps its value, a
 * variable nobody asked for stays away) and that nm_ggml_vk_path() says what
 * the environment said when the choice became final. A FAIL line and exit 1
 * mean the layer did something else.
 *
 * Three builds of this file (vk-path-test.sh makes them):
 *
 *   plain                 the layer as on a Vulkan platform. On a machine with
 *                         a GPU it then also starts device 0 and compares a
 *                         matrix product with the CPU's (NM_VK_PATH_COMPUTE=1),
 *                         which is where the two paths differ.
 *   -DNM_TEST_FAKE_GPU    plus the fake GPU of fake-gpu.c, which says what it
 *                         read when it was started: the device's own word for
 *                         the path, on a machine without a GPU.
 *   -DNM_NO_VULKAN=1      the layer as on macOS and on the Linux CPU build:
 *                         both functions answer -1 and nothing is written.
 */
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ggml.h>
#include <ggml-alloc.h>
#include <ggml-backend.h>
#include <ggml-cpu.h>
#include "nm_ggml_cpu.h"

#ifdef NM_TEST_FAKE_GPU
void nm_fake_gpu_register(void);
int nm_fake_gpu_starts(void);
int nm_fake_gpu_read_at_start(void);
#endif

#define NB_VARS 3
static const struct {
    int flag;
    const char *name;
} vars[NB_VARS] = {
    { NM_GGML_VK_NO_COOPMAT, "GGML_VK_DISABLE_COOPMAT"  },
    { NM_GGML_VK_NO_COOPMAT, "GGML_VK_DISABLE_COOPMAT2" },
    { NM_GGML_VK_NO_F16,     "GGML_VK_DISABLE_F16"      },
};

static int failed;

static void check(int ok, const char *what)
{
    if (!ok) {
        printf("FAIL: %s\n", what);
        failed = 1;
    }
}

/* The three variables as they are now. `value` is a copy: the pointer getenv()
 * returns does not outlive the next change of the environment. */
struct snapshot {
    int there[NB_VARS];
    char value[NB_VARS][64];
};

static void take(struct snapshot *s)
{
    int i;

    for (i = 0; i < NB_VARS; i++) {
        const char *v = getenv(vars[i].name);

        s->there[i] = v != NULL;
        snprintf(s->value[i], sizeof(s->value[i]), "%s", v ? v : "");
    }
}

static void show(const char *label, const struct snapshot *s)
{
    int i;

    printf("%s:", label);
    for (i = 0; i < NB_VARS; i++)
        printf(" %s=%s", vars[i].name, s->there[i] ? s->value[i] : "(unset)");
    printf("\n");
}

static int same(const struct snapshot *a, const struct snapshot *b)
{
    int i;

    for (i = 0; i < NB_VARS; i++)
        if (a->there[i] != b->there[i] || strcmp(a->value[i], b->value[i]))
            return 0;
    return 1;
}

#ifndef NM_NO_VULKAN
/* The flags a snapshot amounts to, by the rule of the header: a flag counts
 * only when every variable behind it is there. */
static int flags_of(const struct snapshot *s)
{
    int flags = NM_GGML_VK_NO_COOPMAT | NM_GGML_VK_NO_F16;
    int i;

    for (i = 0; i < NB_VARS; i++)
        if (!s->there[i])
            flags &= ~vars[i].flag;
    return flags;
}
#endif

static const char *flag_names(int flags)
{
    if (flags < 0)
        return "(no vulkan in this build)";
    switch (flags & (NM_GGML_VK_NO_COOPMAT | NM_GGML_VK_NO_F16)) {
    case NM_GGML_VK_NO_COOPMAT | NM_GGML_VK_NO_F16: return "coopmat+f16";
    case NM_GGML_VK_NO_COOPMAT:                     return "coopmat";
    case NM_GGML_VK_NO_F16:                         return "f16";
    }
    return "none";
}

static int parse_flags(const char *s)
{
    int flags = 0;

    if (s && strstr(s, "coopmat"))
        flags |= NM_GGML_VK_NO_COOPMAT;
    if (s && strstr(s, "f16"))
        flags |= NM_GGML_VK_NO_F16;
    return flags;
}

/* ---- what a device says ------------------------------------------------- */

#define M 256
#define K 256
#define N 64

static float *product_on(ggml_backend_t be, const float *a_src, const float *b_src)
{
    struct ggml_init_params ip = { ggml_tensor_overhead() * 8 + ggml_graph_overhead(), NULL, true };
    struct ggml_context *ctx = ggml_init(ip);
    struct ggml_tensor *a = ggml_new_tensor_2d(ctx, GGML_TYPE_F16, K, M);
    struct ggml_tensor *b = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, K, N);
    struct ggml_tensor *c = ggml_mul_mat(ctx, a, b);
    struct ggml_cgraph *gf = ggml_new_graph(ctx);
    ggml_backend_buffer_t buf;
    ggml_fp16_t *a16;
    float *out = NULL;

    ggml_build_forward_expand(gf, c);
    buf = ggml_backend_alloc_ctx_tensors(ctx, be);
    if (!buf) {
        ggml_free(ctx);
        return NULL;
    }
    a16 = malloc((size_t) M * K * sizeof(*a16));
    ggml_fp32_to_fp16_row(a_src, a16, (size_t) M * K);
    ggml_backend_tensor_set(a, a16, 0, ggml_nbytes(a));
    free(a16);
    ggml_backend_tensor_set(b, b_src, 0, ggml_nbytes(b));
    if (ggml_backend_graph_compute(be, gf) == GGML_STATUS_SUCCESS) {
        out = malloc(ggml_nbytes(c));
        ggml_backend_tensor_get(c, out, 0, ggml_nbytes(c));
    }
    ggml_free(ctx);
    ggml_backend_buffer_free(buf);
    return out;
}

/* One matrix product (F16 by F32, 256x256 by 256x64) on `gpu` and on the CPU,
 * and the largest difference relative to the mean size of the CPU's numbers.
 * Printed, not judged: how far the fast path is from the CPU depends on the
 * card. What can be read off it is whether two runs took the same path. */
static void compare_with_cpu(ggml_backend_t gpu, const char *label)
{
    float *a = malloc(sizeof(float) * M * K), *b = malloc(sizeof(float) * K * N);
    ggml_backend_t cpu = ggml_backend_cpu_init();
    float *on_gpu, *on_cpu;
    size_t i, n = (size_t) M * N;

    srand(99);
    for (i = 0; i < (size_t) M * K; i++) a[i] = (rand() / (float) RAND_MAX) - 0.5f;
    for (i = 0; i < (size_t) K * N; i++) b[i] = (rand() / (float) RAND_MAX) - 0.5f;
    on_gpu = product_on(gpu, a, b);
    on_cpu = cpu ? product_on(cpu, a, b) : NULL;
    if (on_gpu && on_cpu) {
        double sum = 0, worst = 0;

        for (i = 0; i < n; i++)
            sum += fabs(on_cpu[i]);
        for (i = 0; i < n; i++) {
            double d = fabs(on_cpu[i] - on_gpu[i]) / (sum / n);

            if (d > worst)
                worst = d;
        }
        printf("%s_vs_cpu_max_relative=%.3g\n", label, worst);
    } else {
        printf("%s_vs_cpu_max_relative=(the product failed)\n", label);
    }
    free(on_gpu); free(on_cpu); free(a); free(b);
    if (cpu)
        ggml_backend_free(cpu);
}

/* After the choice is final: start a device, and hear what it has to say.
 * `frozen` is the environment as it was right after the choice became final. */
static void start_a_device(const struct snapshot *frozen)
{
    ggml_backend_t be;
    int is_gpu;

    (void) frozen;
    printf("gpu_usable=%d gpu_count=%d backend=%s device=%s\n", nm_ggml_gpu_usable(), nm_ggml_gpu_count(),
           nm_ggml_backend_name(0), nm_ggml_backend_device(0));
    if (nm_ggml_backend_notice())
        printf("guard_notice=%s\n", nm_ggml_backend_notice());

    be = nm_ggml_backend_init(1, 0);
    check(be != NULL, "nm_ggml_backend_init(1, 0) gave no backend at all");
    if (!be)
        return;
    is_gpu = !ggml_backend_is_cpu(be);
    printf("started=%s\n", is_gpu ? "gpu" : "cpu");

#ifdef NM_TEST_FAKE_GPU
    if (getenv("NM_FAKE_GPU")) {
        int read = nm_fake_gpu_read_at_start(), expect = 0, i;

        for (i = 0; i < NB_VARS; i++)
            if (frozen->there[i])
                expect |= 1 << i;
        printf("fake_gpu_starts=%d fake_gpu_read_at_start=%d expected=%d\n", nm_fake_gpu_starts(), read, expect);
        check(nm_fake_gpu_starts() > 0, "the fake GPU was never asked to start");
        check(read == expect, "the device read other variables at its start than the layer kept");
    }
#endif
    if (is_gpu && getenv("NM_VK_PATH_COMPUTE"))
        compare_with_cpu(be, "gpu");
    ggml_backend_free(be);

    /* A Vulkan device the layer refuses (a software rasteriser), started the
     * way whisper.cpp starts its own: straight from ggml's registry. For a
     * machine whose only Vulkan device is one of those. */
    if (getenv("NM_VK_PATH_RAW_DEVICE")) {
        size_t i, n = ggml_backend_dev_count();

        for (i = 0; i < n; i++) {
            ggml_backend_dev_t dev = ggml_backend_dev_get(i);
            enum ggml_backend_dev_type type = ggml_backend_dev_type(dev);
            ggml_backend_t raw;

            if (type != GGML_BACKEND_DEVICE_TYPE_GPU && type != GGML_BACKEND_DEVICE_TYPE_IGPU)
                continue;
            raw = ggml_backend_dev_init(dev, NULL);
            printf("raw_device=%s (%s) started=%d\n", ggml_backend_dev_name(dev), ggml_backend_dev_description(dev), raw != NULL);
            if (raw) {
                compare_with_cpu(raw, "raw");
                ggml_backend_free(raw);
            }
            break;
        }
    }
}

/* ---- the cases ---------------------------------------------------------- */

static struct snapshot at_start;

/* What must hold in every case once the choice is final. */
static void check_final(const struct snapshot *frozen, int path)
{
#ifdef NM_NO_VULKAN
    (void) frozen;
    check(path == -1, "nm_ggml_vk_path() is not -1 on a build without vulkan");
#else
    check(path == flags_of(frozen), "nm_ggml_vk_path() is not what the environment said when the choice became final");
#endif
    check(nm_ggml_vk_path() == path, "nm_ggml_vk_path() changed between two calls");
}

static int case_none(void)
{
    struct snapshot after;
    int path;

    nm_ggml_gpu_usable();
    take(&after);
    show("after_discovery", &after);
    check(same(&at_start, &after), "the environment changed although nobody asked");
    path = nm_ggml_vk_path();
    printf("path=%d (%s)\n", path, flag_names(path));
    check_final(&after, path);
    start_a_device(&after);
    return failed;
}

static int case_early(int flags)
{
    struct snapshot after_request, after;
    int ret, path;

    ret = nm_ggml_vk_request(flags);
    take(&after_request);
    printf("request(%s)=%d\n", flag_names(flags), ret);
    show("after_request", &after_request);
#ifdef NM_NO_VULKAN
    check(ret == -1, "nm_ggml_vk_request() is not -1 on a build without vulkan");
    check(same(&at_start, &after_request), "the environment changed on a build without vulkan");
#else
    check(ret == 1, "a request before the first device start was not granted");
    for (int i = 0; i < NB_VARS; i++) {
        if (at_start.there[i]) {
            check(after_request.there[i] && !strcmp(at_start.value[i], after_request.value[i]),
                  "a variable the caller had set did not keep its value");
        } else if (flags & vars[i].flag) {
            check(after_request.there[i] && !strcmp(after_request.value[i], "1"),
                  "a variable of the request was not set to 1");
        } else {
            check(!after_request.there[i], "a variable nobody asked for was set");
        }
    }
#endif

    nm_ggml_gpu_usable();
    take(&after);
    check(same(&after_request, &after), "the environment changed during the discovery");
    path = nm_ggml_vk_path();
    printf("path=%d (%s)\n", path, flag_names(path));
    check_final(&after, path);
#ifndef NM_NO_VULKAN
    check((path & flags) == flags, "the path lacks a flag that was granted");
#endif
    start_a_device(&after);
    return failed;
}

static int case_late(int flags)
{
    struct snapshot frozen, after;
    int ret, path;

    nm_ggml_gpu_usable();
    take(&frozen);
    path = nm_ggml_vk_path();
    printf("path=%d (%s)\n", path, flag_names(path));
    check(same(&at_start, &frozen), "the environment changed although nobody had asked yet");
    check_final(&frozen, path);
#ifdef NM_TEST_FAKE_GPU
    printf("fake_gpu_starts_before_request=%d\n", nm_fake_gpu_starts());
#endif

    ret = nm_ggml_vk_request(flags);
    take(&after);
    printf("request(%s)=%d\n", flag_names(flags), ret);
    show("after_request", &after);
#ifdef NM_NO_VULKAN
    check(ret == -1, "nm_ggml_vk_request() is not -1 on a build without vulkan");
#else
    /* Too late, unless the process has the flags anyway: then yes is true. */
    check(ret == ((path & flags) == flags), "a late request was not answered by what the process has");
#endif
    check(same(&frozen, &after), "a late request changed the environment");
    check(nm_ggml_vk_path() == path, "a late request changed the path");
    start_a_device(&frozen);
    return failed;
}

static int case_twice(void)
{
    struct snapshot after;
    int a, b, c, path;

    a = nm_ggml_vk_request(NM_GGML_VK_NO_COOPMAT);
    b = nm_ggml_vk_request(NM_GGML_VK_NO_F16);
    nm_ggml_gpu_usable();
    take(&after);
    path = nm_ggml_vk_path();
    c = nm_ggml_vk_request(NM_GGML_VK_NO_COOPMAT | NM_GGML_VK_NO_F16);
    printf("request(coopmat)=%d request(f16)=%d path=%d (%s) late_request(coopmat+f16)=%d\n", a, b, path, flag_names(path), c);
    show("after_discovery", &after);
#ifdef NM_NO_VULKAN
    check(a == -1 && b == -1 && c == -1, "nm_ggml_vk_request() is not -1 on a build without vulkan");
    check(same(&at_start, &after), "the environment changed on a build without vulkan");
#else
    check(a == 1 && b == 1, "one of two requests before the first device start was not granted");
    check(path == (NM_GGML_VK_NO_COOPMAT | NM_GGML_VK_NO_F16), "two requests did not add up");
    check(c == 1, "a late request for what is in force already was refused");
#endif
    check_final(&after, path);
    start_a_device(&after);
    return failed;
}

/* Not through the layer: the way a filter set the variables before #148. */
static void set_behind(const char *name)
{
#if defined(_WIN32)
    char pair[64];

    snprintf(pair, sizeof(pair), "%s=1", name);
    _putenv(pair);
#else
    setenv(name, "1", 1);
#endif
}

static int case_behind(int flags)
{
    struct snapshot frozen, now;
    int path, i;

    nm_ggml_gpu_usable();
    take(&frozen);
    path = nm_ggml_vk_path();
    printf("path=%d (%s)\n", path, flag_names(path));
    check_final(&frozen, path);

    for (i = 0; i < NB_VARS; i++)
        if (flags & vars[i].flag)
            set_behind(vars[i].name);
    take(&now);
    show("set_behind_the_layer", &now);
    /* The layer cannot know, and says what it kept. That is its promise, and
     * the reason a filter must not do this. */
    check(nm_ggml_vk_path() == path, "the path changed after the choice was final");
    printf("path_after=%d (%s)\n", nm_ggml_vk_path(), flag_names(nm_ggml_vk_path()));
    /* The device reads the environment as it is now, not as it was kept. */
    start_a_device(&now);
    return failed;
}

#define NB_THREADS 8
static volatile int go;
static int thread_flag[NB_THREADS], thread_ret[NB_THREADS];

static void *asker(void *arg)
{
    int i = (int) (size_t) arg;

    while (!go)
        ;
    thread_ret[i] = nm_ggml_vk_request(thread_flag[i]);
    return NULL;
}

/* Requests racing the moment the choice becomes final. Whichever side wins,
 * each answer has to be true: a yes means the flag is in the path, a no means
 * it is not. */
static int case_threads(void)
{
    pthread_t th[NB_THREADS];
    struct snapshot after;
    int i, path, granted = 0;

    for (i = 0; i < NB_THREADS; i++) {
        thread_flag[i] = i & 1 ? NM_GGML_VK_NO_F16 : NM_GGML_VK_NO_COOPMAT;
        if (pthread_create(&th[i], NULL, asker, (void *) (size_t) i)) {
            printf("FAIL: pthread_create\n");
            return 1;
        }
    }
    go = 1;
    nm_ggml_gpu_usable();
    for (i = 0; i < NB_THREADS; i++)
        pthread_join(th[i], NULL);
    take(&after);
    path = nm_ggml_vk_path();
    for (i = 0; i < NB_THREADS; i++) {
#ifdef NM_NO_VULKAN
        check(thread_ret[i] == -1, "nm_ggml_vk_request() is not -1 on a build without vulkan");
#else
        check(thread_ret[i] == ((path & thread_flag[i]) == thread_flag[i]), "a thread was told something the path does not bear out");
#endif
        granted += thread_ret[i] == 1;
    }
    printf("granted=%d of %d path=%d (%s)\n", granted, NB_THREADS, path, flag_names(path));
    show("after_discovery", &after);
    check_final(&after, path);
    return failed;
}

int main(int argc, char **argv)
{
    const char *mode = argc > 1 ? argv[1] : "none";
    int flags = parse_flags(argc > 2 ? argv[2] : "coopmat");
    int rc;

    setvbuf(stdout, NULL, _IONBF, 0);
    take(&at_start);
    show("at_start", &at_start);
#ifdef NM_TEST_FAKE_GPU
    /* Before the first call into the layer, so that its discovery finds it. */
    nm_fake_gpu_register();
#endif

    if (!strcmp(mode, "early"))
        rc = case_early(flags);
    else if (!strcmp(mode, "late"))
        rc = case_late(flags);
    else if (!strcmp(mode, "twice"))
        rc = case_twice();
    else if (!strcmp(mode, "threads"))
        rc = case_threads();
    else if (!strcmp(mode, "behind"))
        rc = case_behind(flags);
    else if (!strcmp(mode, "none"))
        rc = case_none();
    else {
        printf("FAIL: unknown case '%s'\n", mode);
        return 2;
    }
    if (!rc)
        printf("PASS\n");
    return rc;
}
