/*
 * Which ggml CPU backend variant this process selected.
 *
 * The binary carries several instruction-set variants of ggml's CPU backend;
 * ggml_cpu_dispatch.c picks one the first time ggml asks for a CPU backend.
 * Returns a stable string such as "x64", "sse42", "ivybridge", "haswell",
 * or an ARM level such as "armv8.2+dotprod+fp16".
 */
#ifndef NM_GGML_CPU_H
#define NM_GGML_CPU_H

#include <ggml-backend.h>

#ifdef __cplusplus
extern "C" {
#endif

const char *nm_ggml_cpu_variant_name(void);

/*
 * Which device should a filter run on?
 *
 * The functions below share one cached decision, taken the first time any of
 * them is called. That first call is also what runs the software-Vulkan guard,
 * so it MUST happen before anything else in the process touches ggml's backend
 * registry - see ggml_cpu_dispatch.c for why that ordering is a correctness
 * requirement and not a preference.
 *
 * CALL THEM UNCONDITIONALLY. In particular, do not put one on the right-hand
 * side of an `&&` whose left-hand side can be false: C short-circuits, the
 * guard then never runs, and the next thing that touches ggml's registry
 * segfaults on a machine with software Vulkan installed. That is not
 * hypothetical - it shipped once, as `use_gpu && nm_ggml_gpu_usable()`, and
 * `use_gpu=0` is precisely the option someone sets when a GPU is misbehaving.
 *
 * SIDE EFFECT, deliberate and load bearing: on Linux the first call may
 * rewrite this PROCESS's VK_ICD_FILENAMES and VK_DRIVER_FILES, because the
 * Vulkan loader is global and some drivers kill a statically linked binary
 * during enumeration. FFmpeg's own Vulkan code (the vulkan hwaccel,
 * libplacebo) reads the same two variables and therefore sees the same reduced
 * driver list. This happens only when a probe PROVED a crash, or when a
 * hardware-only list can be substituted for one containing a software
 * rasteriser; an inconclusive probe changes nothing at all. The first call
 * also forks, once. Call these early, from one thread, for both reasons.
 */

/*
 * ABOUT `gpu_device`, which every function below that takes one means the same
 * way: the index of a GPU among the GPU and IGPU devices ggml enumerates, in
 * enumeration order. That is whisper.cpp's own counting
 * (whisper_backend_init_gpu walks ggml_backend_dev_get(i) and takes the
 * gpu_device'th device whose type is GPU or IGPU), and matching it is the whole
 * point: these functions exist to report what ran, and on a two-GPU machine
 * with gpu_device=1 an index-less answer named device 0 while the work happened
 * on device 1. An index past the end is not an error - whisper falls back to
 * the CPU there, and so do these.
 */

/*
 * A ready backend: the `gpu_device`'th GPU when `use_gpu` is non-zero and that
 * one is usable, otherwise the best CPU instruction-set variant. Returns NULL
 * only if even the CPU backend could not be created. The caller owns the result
 * and releases it with ggml_backend_free().
 *
 * A caller that asked for the GPU has to look at what it was handed: a GPU
 * that was there when the devices were listed and does not start now gives the
 * CPU backend, not NULL. ggml_backend_is_cpu() (ggml-cpu.h) on the result is
 * the test; the functions below say what is available, not what started
 * (#151).
 */
ggml_backend_t nm_ggml_backend_init(int use_gpu, int gpu_device);

/*
 * 1 when the GPU path is usable at all: at least one GPU/IGPU device exists and
 * NONE of them is a software rasteriser. Deliberately index-independent,
 * because the property it guarantees has to hold for whatever index a caller
 * (or whisper.cpp, which we cannot steer) ends up selecting. Pair it with
 * nm_ggml_gpu_count() when you need to know whether a specific index exists.
 */
int nm_ggml_gpu_usable(void);

/*
 * How many GPU/IGPU devices there are, in the order above. 0 when the GPU path
 * is unusable for any reason. A caller whose gpu_device is >= this will get the
 * CPU, and should say so rather than name a device.
 */
int nm_ggml_gpu_count(void);

/*
 * "vulkan" - or whatever ggml calls the registry owning that device, folded to
 * lower case - when the `gpu_device`'th GPU is usable, otherwise "cpu". This
 * says what is AVAILABLE at that index, not what a given filter chose: a filter
 * started with use_gpu=0 reports "cpu" from its own flag rather than asking
 * here.
 */
const char *nm_ggml_backend_name(int gpu_device);

/*
 * That device's description, e.g. "NVIDIA GeForce RTX 3070", or the selected
 * CPU variant name when the index has no usable GPU behind it. Same caveat as
 * above: it answers "what is available", not "what did this filter use".
 */
const char *nm_ggml_backend_device(int gpu_device);

/*
 * One sentence about anything surprising the guard did to this process -
 * drivers it had to disable, a probe it could not run - or NULL, which is the
 * answer on every machine where nothing was wrong. Filters log it once at
 * AV_LOG_INFO so that a user whose GPU quietly vanished has something to pull
 * on; without it the guard is completely silent about removing a driver.
 */
const char *nm_ggml_backend_notice(void);

/*
 * THE VULKAN PATH: exact, or fast (#148).
 *
 * Where a card has them, ggml's Vulkan backend multiplies with cooperative
 * matrices (KHR_cooperative_matrix, NV_cooperative_matrix2) and computes in
 * 16-bit floats. That is the fast path, and its result is not the CPU's to
 * rounding: measured with the upscale filter, up to 0.0106 of the full scale
 * with cooperative matrices against 0.000002 without, for 100 ms a frame
 * against 138 ms.
 *
 * ggml 1.0.0 has one switch for this, the environment of the process:
 * GGML_VK_DISABLE_COOPMAT, GGML_VK_DISABLE_COOPMAT2 and GGML_VK_DISABLE_F16.
 * It asks only whether a variable is there, not what it holds, and it asks
 * once per device, when that device starts for the first time. What the device
 * read then holds for every backend made on it and every filter that uses it,
 * until the process ends. So a filter that sets the variables itself is too
 * late whenever another ggml filter of the same command started the GPU first,
 * and it does not find out. The two functions below are the one place that
 * sets them, and the way to find out. A filter must not set these variables
 * itself any more.
 *
 * HOW A FILTER USES THEM
 *
 *   1. In its init() callback, when its options ask for the GPU and for the
 *      exact result:
 *
 *          granted = nm_ggml_vk_request(NM_GGML_VK_NO_COOPMAT);
 *
 *      init(), not config_props(): the ffmpeg program creates every filter of
 *      every graph of a command before it configures the first one, so a
 *      request made in init() comes before the first nm_ggml_gpu_usable() of
 *      any filter, whatever the order of the filters. A request made at the
 *      top of config_props() is in time only when the filter happens to be
 *      configured before every other ggml filter.
 *
 *   2. In config_props(), as before: nm_ggml_gpu_usable() first and
 *      unconditionally, then nm_ggml_backend_init().
 *
 *   3. When the backend it was handed is Vulkan's (nm_ggml_backend_name() says
 *      "vulkan" and the backend is not the CPU's):
 *
 *          path = nm_ggml_vk_path();
 *
 *      and it writes in its log and its metadata what `path` says, not what it
 *      asked for: it has the path it wanted when `path` holds every flag of
 *      its request.
 *
 * WHICH FLAGS a filter needs for the CPU's result is the filter's to measure,
 * on its own model: it depends on the operations and on the type of the
 * weights. For upscale it is NM_GGML_VK_NO_COOPMAT (the figures above). One
 * product of an F16 matrix with an F32 one on an RTX 3070
 * (tools/ggml-variants/vk-path-test.c) differs from the CPU's by 0.0078 of the
 * mean size with no flag, 0.0165 with NM_GGML_VK_NO_COOPMAT alone, 0.0009 with
 * NM_GGML_VK_NO_F16 alone and 0.000003 with both.
 *
 * WHEN THE CHOICE IS FINAL: at the first call, by any filter of the process,
 * of one of the device functions above (nm_ggml_gpu_usable() and the others
 * that take the cached decision). From then on this layer changes nothing, so
 * every Vulkan device the process starts afterwards, through
 * nm_ggml_backend_init() or by whisper.cpp itself, reads the same variables.
 *
 * WHAT THIS DOES NOT DO, because ggml 1.0.0 cannot:
 *
 *   - It is still one path for the whole process. A filter that asks for the
 *     exact path slows every other ggml filter of the same command on Vulkan,
 *     and a filter that did not ask gets it too.
 *   - A request that comes too late is refused, not honoured: the filter then
 *     computes on the path the process has, and nm_ggml_vk_path() tells it.
 *   - It only reports what the variables said when the choice became final. A
 *     filter or a library that changes them later, behind this layer's back,
 *     makes the report wrong for a device that starts after that.
 *   - Without a flag the card decides: a card without cooperative matrices or
 *     16-bit floats does not use them, whatever nm_ggml_vk_path() says.
 *
 * METAL AND THE CPU. On a build without ggml's Vulkan backend (the two macOS
 * builds, which use Metal, and the Linux CPU build) both functions return -1
 * and touch nothing: the variables are Vulkan's, and whether Metal's result is
 * the CPU's to rounding is not measured. On the CPU there is nothing to
 * switch: a filter that runs on the CPU has the CPU's result, and a request it
 * made earlier costs nothing.
 */

/* No cooperative matrices: GGML_VK_DISABLE_COOPMAT and GGML_VK_DISABLE_COOPMAT2. */
#define NM_GGML_VK_NO_COOPMAT 1
/* No 16-bit floats in the shaders: GGML_VK_DISABLE_F16. */
#define NM_GGML_VK_NO_F16     2

/*
 * Ask for a Vulkan path. `flags` is NM_GGML_VK_NO_COOPMAT, NM_GGML_VK_NO_F16
 * or both. Requests add up: what one filter asked for stays in force when
 * another asks for less. This is the one function of this header that must
 * come BEFORE nm_ggml_gpu_usable(); it never touches ggml and never looks for
 * a device, so it does not start the discovery the other functions start.
 *
 * Returns
 *    1  every flag asked for is in force for this process. Either this call
 *       set the variables, or an earlier request did, or the user had them in
 *       the environment already.
 *    0  too late: the choice was final before this call and lacks at least one
 *       of the flags. Nothing was changed. nm_ggml_vk_path() says which path
 *       the process has. (Also the answer should the C library refuse to set
 *       a variable; then, too, the flag is not in force.)
 *   -1  this build has no Vulkan backend. Nothing was changed.
 *
 * A variable that is in the environment already is never written, so the
 * user's own setting (and its value) stays as it was. A variable this function
 * sets gets the value "1". It never removes one: what the user set holds for
 * every filter of the process, asked or not.
 *
 * SIDE EFFECT: it changes the environment of the process, which is the only
 * switch ggml has. Calls from several threads are safe against each other and
 * against this layer's own readers (one lock), and no further: the C library
 * does not protect a getenv() elsewhere in the process from a variable being
 * added. Only the first request for a flag writes, and from init() in the
 * ffmpeg program that is while the command line is read, on the main thread,
 * before any filter thread exists. That is the second reason for init().
 */
int nm_ggml_vk_request(int flags);

/*
 * The Vulkan path this process has: NM_GGML_VK_NO_COOPMAT and
 * NM_GGML_VK_NO_F16 or'ed together, 0 for ggml's default (the fast path), or
 * -1 on a build without a Vulkan backend. A flag is reported only when every
 * variable behind it was in the environment at the moment the choice became
 * final, whoever put it there.
 *
 * Like the device functions above it takes the process's decision when that
 * has not happened yet, so the answer never changes afterwards. That also
 * means it ends the time in which nm_ggml_vk_request() can be granted: call it
 * after nm_ggml_gpu_usable(), never before the request.
 */
int nm_ggml_vk_path(void);

#ifdef __cplusplus
}
#endif

#endif /* NM_GGML_CPU_H */
