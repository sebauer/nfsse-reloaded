// NFSSE Reloaded: the player's engine simulated live (docs/SOUND.md "Live engine"). A GDExtension on Godot's plain C
// interface (no godot-cpp) around firing-order's engine simulation (firing-order/, MIT).
//
//   NfsseEngineStream    AudioStream. Owns one simulated engine and its thread. Methods (every argument and result is a
//                        float): start, drive, view, gains, param, stat ... (see METHODS at the end).
//   NfsseEnginePlayback  its AudioStreamPlaybackResampled (48 kHz -> Godot's mix rate): only copies from the ring buffer.
//
// Threads: the main thread sets targets under a mutex; the simulation thread fills the ring ahead of the audio thread by
// LEAD frames; the audio thread reads the ring without locks. Nobody reading (paused, stopped) = ring full = the
// simulation sleeps.
#include <condition_variable>
#include "live_engine.h"
#include "selftest.h"
#include "gdextension_interface.h"            // dumped from the Godot binary by build.py

namespace {

constexpr int LEAD = 1280;                    // frames the simulation runs ahead (26.7 ms): the latency it adds at most
constexpr int LEAD_STEP = 512, LEAD_MAX = 6144;     // an audio driver that takes more at once: the lead grows per underrun
constexpr int RING = 8192;                    // power of two

struct Core {
    // targets, main thread -> simulation thread
    std::mutex mx; std::condition_variable cv;
    double rpm = 700, gas = 0, glide = 0; bool cut = false, free = false; uint32_t seq = 0;
    std::atomic<double> cabin{0}, viewFade{0.15}, damping{1}, gainOut{1}, gainCab{1};
    std::array<std::atomic<double>, PARAMS> param;      // params.h; NaN = the variant's own value
    std::atomic<bool> quit{false}, ready{false}, failed{false};
    std::atomic<bool> poison{false};          // checks only: spoil one block
    std::atomic<uint32_t> broken{0};          // how often the simulation ran away and was made anew
    std::atomic<uint32_t> lead{LEAD};
    // ring buffer, simulation thread -> audio thread
    std::array<float, RING * 2> ring{}; std::atomic<uint32_t> head{0}, tail{0};
    // audio thread only
    bool starved = true; float last[2]{}, level = 0;
    // statistics
    std::atomic<double> rpmNow{0}, cpu{0}, made{0}; std::atomic<uint32_t> underruns{0}, lost{0}, minFill{RING};
    static inline std::atomic<int> threads{0};
    int variant = 0; std::thread thread;

    Core() { for (auto& p : param) p = std::nan(""); }
    ~Core() { quit = true; cv.notify_all(); if (thread.joinable()) thread.join(); }
    void start(int v) {                       // once; the targets may be set before
        if (thread.joinable()) return;
        variant = v; ++threads; thread = std::thread([this] { run(); --threads; });
    }
    uint32_t fill() const { return head.load(std::memory_order_acquire) - tail.load(std::memory_order_acquire); }

    void run() {
        flushDenormals();
        const LiveCar own = viper(variant); const Values def = valuesOf(own);
        auto wanted = [&] { Values v; for (int i = 0; i < PARAMS; ++i) { const double p = param[i]; v[i] = std::isnan(p) ? def[i] : clampParam(i, p); } return v; };
        // Parameters can drive the simulation over the edge. Then the block is dropped and the engine made anew with the last
        // values that ran well; the ones that broke it stay refused until they change.
        const Values first = wanted(); const LiveCar car = carWith(own, first);
        Values good = first, refused{}, tried = first; bool refuse = false; int well = 0;
        std::unique_ptr<LiveEngine> e; uint32_t seen = 0; std::array<float, BLOCK * 2> x;
        auto make = [&](const Values& v) {        // calibrates its levels: about 0.1 s
            e = std::make_unique<LiveEngine>(car, v);
            { std::lock_guard<std::mutex> l(mx); seen = seq; e->target(rpm, gas, false, 0, free); }
            e->cabin = cabin; e->gainOut = gainOut; e->gainCab = gainCab; e->snap();
        };
        auto block = [&] {
            { std::lock_guard<std::mutex> l(mx); if (seq != seen) { seen = seq; e->target(rpm, gas, cut, glide, free); } }
            e->cabin = cabin; e->viewFade = viewFade; e->gainOut = gainOut; e->gainCab = gainCab;
            Values v = wanted();
            if (refuse) { if (v == refused) v = good; else refuse = false; }
            e->want = v; e->damping = damping;
            e->block(x.data()); rpmNow = e->rpmNow();
            if (poison.exchange(false)) return false;
            for (float q : x) if (!std::isfinite(q)) return false;
            if (v != tried) { tried = v; well = 0; } else if (++well == 200) good = v;       // about a second
            return true;
        };
        make(first);
        for (int i = 0; i < 280 && !quit; ++i) if (!block()) { ++broken; failed = true; return; }     // 1.5 s so the filters and the level control settle; not played
        ready = true;
        while (!quit) {
            if (fill() + BLOCK > lead) {
                std::unique_lock<std::mutex> l(mx);
                cv.wait_for(l, std::chrono::milliseconds(3)); continue;
            }
            const double step = static_cast<double>(BLOCK) / RATE; const auto t0 = std::chrono::steady_clock::now();
            if (!block()) {
                refused = wanted(); if (good == tried) good = first; tried = good; well = 0; refuse = true; ++broken;
                make(good); for (int i = 0; i < 60 && !quit; ++i) if (!block()) { good = def; make(good); }
                continue;
            }
            const uint32_t h = head.load(std::memory_order_relaxed);
            for (int i = 0; i < BLOCK; ++i) for (int k = 0; k < 2; ++k) ring[((h + i) % RING) * 2 + k] = x[2 * i + k];
            head.fetch_add(BLOCK, std::memory_order_release);
            cpu = cpu + std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count(); made = made + step;
        }
    }

    // Audio thread. Short of data: fade the last value out, wait until half the lead is back, fade in again.
    void read(float* o, int n) {
        const uint32_t have = fill(); uint32_t t = tail.load(std::memory_order_relaxed), got = 0;
        if (starved && have >= lead / 2) { starved = false; level = 0; }
        if (!starved) { uint32_t m = minFill.load(); if (have < m) minFill = have; }
        for (int i = 0; i < n; ++i, o += 2) {
            if (!starved && got == have) { starved = true; ++underruns; lead = std::min<uint32_t>(lead + LEAD_STEP, LEAD_MAX); }
            if (starved) { if (ready) ++lost; for (int k = 0; k < 2; ++k) o[k] = last[k] *= 0.985f; continue; }
            level = std::min(1.0f, level + 1.0f / 480);
            for (int k = 0; k < 2; ++k) o[k] = last[k] = level * ring[((t + got) % RING) * 2 + k];
            ++got;
        }
        tail.store(t + got, std::memory_order_release);
        cv.notify_one();
    }
};

// ---- Godot's C interface ------------------------------------------------------------------------------------------
GDExtensionClassLibraryPtr lib;
struct Name { alignas(8) unsigned char d[8]{}; };                // a StringName / String: 8 opaque bytes
bool same(const Name& a, GDExtensionConstStringNamePtr b) { return std::memcmp(a.d, b, 8) == 0; }     // interned
#define API(type, var) GDExtensionInterface##type var
API(StringNameNewWithLatin1Chars, name_new); API(StringNewWithLatin1Chars, string_new);
API(ClassdbConstructObject3, construct); API(ObjectSetInstance, set_instance); API(RefSetObject, ref_set);
API(ClassdbRegisterExtensionClass6, register_class); API(ClassdbUnregisterExtensionClass, unregister_class);
API(ClassdbRegisterExtensionClassMethod, register_method); API(ClassdbGetMethodBind, method_bind);
API(ObjectMethodBindPtrcall, ptrcall);
GDExtensionVariantFromTypeConstructorFunc from_float; GDExtensionTypeFromVariantConstructorFunc to_float;
GDExtensionMethodBindPtr begin_resample, unreference, notification;
Name N_STREAM, N_PLAYBACK, N_BASE_STREAM, N_BASE_PLAYBACK, EMPTY_NAME, EMPTY_STRING;
Name V_INSTANTIATE, V_LENGTH, V_MONO, V_START, V_STOP, V_PLAYING, V_LOOPS, V_POSITION, V_SEEK, V_MIX, V_RATE;
Name name(const char* s) { Name n; name_new(n.d, s, true); return n; }

struct Stream { GDExtensionObjectPtr obj; std::shared_ptr<Core> core = std::make_shared<Core>(); };
struct Playback { GDExtensionObjectPtr obj; std::shared_ptr<Core> core; std::atomic<bool> playing{false}; double t = 0; };

void postinit(GDExtensionObjectPtr o) {
    int64_t what = 0; uint8_t reversed = 0; GDExtensionConstTypePtr a[] = {&what, &reversed}; ptrcall(notification, o, a, nullptr);
}
template <class T> GDExtensionObjectPtr create(const Name& base, const Name& cls, T* self, bool notify) {
    self->obj = construct(base.d); set_instance(self->obj, cls.d, self); if (notify) postinit(self->obj);
    return self->obj;
}
GDExtensionObjectPtr new_stream(void*, GDExtensionBool n) { return create(N_BASE_STREAM, N_STREAM, new Stream, n); }
GDExtensionObjectPtr new_playback(void*, GDExtensionBool n) { return create(N_BASE_PLAYBACK, N_PLAYBACK, new Playback, n); }
void free_stream(void*, GDExtensionClassInstancePtr p) { delete static_cast<Stream*>(p); }
void free_playback(void*, GDExtensionClassInstancePtr p) { delete static_cast<Playback*>(p); }

using Ptr = GDExtensionClassInstancePtr; using Args = const GDExtensionConstTypePtr*; using Ret = GDExtensionTypePtr;
Playback& P(Ptr p) { return *static_cast<Playback*>(p); }
void s_instantiate(Ptr p, Args, Ret r) {
    auto* q = new Playback; q->core = static_cast<Stream*>(p)->core;
    ref_set(r, create(N_BASE_PLAYBACK, N_PLAYBACK, q, true));                    // the caller's reference
    uint8_t die = 0; ptrcall(unreference, q->obj, nullptr, &die);                // ours, from the construction
}
void zero_d(Ptr, Args, Ret r) { *static_cast<double*>(r) = 0; }
void zero_i(Ptr, Args, Ret r) { *static_cast<int64_t*>(r) = 0; }
void zero_b(Ptr, Args, Ret r) { *static_cast<uint8_t*>(r) = 0; }
void p_start(Ptr p, Args, Ret) { P(p).t = 0; ptrcall(begin_resample, P(p).obj, nullptr, nullptr); P(p).playing = true; }
void p_stop(Ptr p, Args, Ret) { P(p).playing = false; }
void p_playing(Ptr p, Args, Ret r) { *static_cast<uint8_t*>(r) = P(p).playing; }
void p_position(Ptr p, Args, Ret r) { *static_cast<double*>(r) = P(p).t; }
void p_seek(Ptr, Args, Ret) {}
void p_rate(Ptr, Args, Ret r) { *static_cast<double*>(r) = RATE; }
void p_mix(Ptr p, Args a, Ret r) {
    float* o = *static_cast<float* const*>(a[0]); const int64_t n = *static_cast<const int64_t*>(a[1]);
    P(p).core->read(o, static_cast<int>(n)); P(p).t += static_cast<double>(n) / RATE; *static_cast<int64_t*>(r) = n;
}
GDExtensionClassCallVirtual stream_virtual(void*, GDExtensionConstStringNamePtr n, uint32_t) {
    return same(V_INSTANTIATE, n) ? s_instantiate : same(V_LENGTH, n) ? zero_d : same(V_MONO, n) ? zero_b : nullptr;
}
GDExtensionClassCallVirtual playback_virtual(void*, GDExtensionConstStringNamePtr n, uint32_t) {
    return same(V_MIX, n) ? p_mix : same(V_RATE, n) ? p_rate : same(V_START, n) ? p_start : same(V_STOP, n) ? p_stop
         : same(V_PLAYING, n) ? p_playing : same(V_POSITION, n) ? p_position : same(V_LOOPS, n) ? zero_i : same(V_SEEK, n) ? p_seek : nullptr;
}

// Script methods: floats in, a float out.
struct Method { const char* name; uint32_t argc; double (*call)(Core&, const double*); };
const Method METHODS[] = {
    // start(variant 1 ... VIPER_VARIANTS): builds the engine on its own thread; stat(0) = 1 once it can play
    {"start", 1, [](Core& c, const double* a) { c.start(static_cast<int>(clampd(a[0], 1, VIPER_VARIANTS))); return 0.0; }},
    // drive(rpm, gas 0..1, cut 0/1, glide s, free 0/1): the engine's next state, reached over `glide` seconds; cut = at the
    // rev limiter, free = the clutch is open
    {"drive", 5, [](Core& c, const double* a) { std::lock_guard<std::mutex> l(c.mx);
        c.rpm = clampd(a[0], 0, 9000); c.gas = clampd(a[1], 0, 1); c.cut = a[2] > 0.5; c.glide = clampd(a[3], 0, 1); c.free = a[4] > 0.5; ++c.seq; return 0.0; }},
    // view(cabin 0/1, fade s, damping 0 ... 2): which microphone is heard, how much the cabin muffles (1 = 620 Hz, 0 = open)
    {"view", 3, [](Core& c, const double* a) { c.viewFade = a[1]; c.cabin = a[0] > 0.5 ? 1.0 : 0.0; c.damping = clampd(a[2], 0, 2); return 0.0; }},
    // gains(outside, cabin): linear
    {"gains", 2, [](Core& c, const double* a) { c.gainOut = a[0]; c.gainCab = a[1]; return 0.0; }},
    // param(i, value): parameter i of params.h; NaN = the variant's own value. Those that need a rebuild count before start only
    {"param", 2, [](Core& c, const double* a) { const int i = static_cast<int>(a[0]); if (i >= 0 && i < PARAMS) c.param[i] = a[1]; return 0.0; }},
    // info(variant, i, what): 0 lowest, 1 highest, 2 the variant's own value, 3 needs a rebuild; i = -1: how many there are
    {"info", 3, [](Core&, const double* a) -> double { const int i = static_cast<int>(a[1]), k = static_cast<int>(a[2]); if (i < 0) return PARAMS; if (i >= PARAMS) return 0;
        return k == 0 ? PARAM[i].lo : k == 1 ? PARAM[i].hi : k == 2 ? valuesOf(viper(static_cast<int>(clampd(a[0], 1, VIPER_VARIANTS))))[i] : PARAM[i].rebuild; }},
    // letter(i, k): letter k of its name (0 = past the end)
    {"letter", 2, [](Core&, const double* a) -> double { const int i = static_cast<int>(a[0]), k = static_cast<int>(a[1]); if (i < 0 || i >= PARAMS) return 0;
        return k >= 0 && k < static_cast<int>(std::strlen(PARAM[i].name)) ? PARAM[i].name[k] : 0; }},
    // check(what, variant): selftest.h, without a thread: 0 the fixed run's hash, 1 runs that are not finite with a parameter at
    // its end (0 with the room and without the smoothing it had at 818109a), 2 which was the first (2 i, + 1 = highest; after 1), 3 deviation of the sources' sum (dB)
    {"check", 2, [](Core&, const double* a) -> double { static int worst = -1; const int v = static_cast<int>(clampd(a[1], 1, VIPER_VARIANTS));
        switch (static_cast<int>(a[0])) {
            case 0: return std::async(std::launch::async, [v] { flushDenormals(); LiveCar was = viper(v); was.tuning.roomOut = 0.16; was.tuning.roomCab = 0.05; was.tuning.revSmooth = 0; was.tuning.idleRpm = 850; was.tuning.toneLo = 80; was.tuning.floorOut = was.tuning.floorCab = -21; auto e = std::make_unique<LiveEngine>(was); return selftest::run(*e).hash; }).get();
            case 1: return selftest::extremes(v, &worst); case 2: return worst; case 3: return selftest::sources(v); default: return 0; } }},
    // stat(k): 0 ready, 1 rpm now, 2 underruns, 3 frames lost, 4 lowest fill (frames), 5 CPU s, 6 audio s made, 7 lead (s),
    // 8 simulation threads alive (all engines), 9 how often it ran away and was made anew, 10 it broke before it could play;
    // -1 resets 2..6; -2 (checks) spoils one block
    {"stat", 1, [](Core& c, const double* a) -> double { switch (static_cast<int>(a[0])) {
        case -2: c.poison = true; return 0;
        case -1: c.underruns = 0; c.lost = 0; c.minFill = RING; c.cpu = 0; c.made = 0; return 0;
        case 0: return c.ready; case 1: return c.rpmNow; case 2: return c.underruns; case 3: return c.lost; case 4: return c.minFill;
        case 5: return c.cpu; case 6: return c.made; case 7: return static_cast<double>(c.lead) / RATE;
        case 8: return Core::threads; case 9: return c.broken; case 10: return c.failed; default: return 0; } }},
};
void method_ptrcall(void* u, Ptr p, Args a, Ret r) {
    const auto* m = static_cast<const Method*>(u); double v[5]{};
    for (uint32_t i = 0; i < m->argc; ++i) v[i] = *static_cast<const double*>(a[i]);
    *static_cast<double*>(r) = m->call(*static_cast<Stream*>(p)->core, v);
}
void method_call(void* u, Ptr p, const GDExtensionConstVariantPtr* a, GDExtensionInt n, GDExtensionVariantPtr r, GDExtensionCallError* err) {
    const auto* m = static_cast<const Method*>(u); double v[5]{};
    if (n != m->argc) { err->error = n < m->argc ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS; err->expected = m->argc; return; }
    for (uint32_t i = 0; i < m->argc; ++i) to_float(&v[i], const_cast<GDExtensionVariantPtr>(a[i]));
    double x = m->call(*static_cast<Stream*>(p)->core, v); from_float(r, &x); err->error = GDEXTENSION_CALL_OK;
}

void add_class(const Name& cls, const Name& base, GDExtensionClassCreateInstance3 make, GDExtensionClassFreeInstance del, GDExtensionClassGetVirtual2 virt) {
    GDExtensionClassCreationInfo6 i{}; i.is_exposed = true; i.create_instance_func = make; i.free_instance_func = del; i.get_virtual_func = virt;
    register_class(lib, cls.d, base.d, &i);
}
GDExtensionMethodBindPtr bind(const char* cls, const char* method, GDExtensionInt hash) { Name c = name(cls), m = name(method); return method_bind(c.d, m.d, hash); }

void initialize(void*, GDExtensionInitializationLevel level) {
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
    N_STREAM = name("NfsseEngineStream"); N_PLAYBACK = name("NfsseEnginePlayback");
    N_BASE_STREAM = name("AudioStream"); N_BASE_PLAYBACK = name("AudioStreamPlaybackResampled"); EMPTY_NAME = name(""); string_new(EMPTY_STRING.d, "");
    V_INSTANTIATE = name("_instantiate_playback"); V_LENGTH = name("_get_length"); V_MONO = name("_is_monophonic");
    V_START = name("_start"); V_STOP = name("_stop"); V_PLAYING = name("_is_playing"); V_LOOPS = name("_get_loop_count");
    V_POSITION = name("_get_playback_position"); V_SEEK = name("_seek"); V_MIX = name("_mix_resampled"); V_RATE = name("_get_stream_sampling_rate");
    begin_resample = bind("AudioStreamPlaybackResampled", "begin_resample", 3218959716);
    unreference = bind("RefCounted", "unreference", 2240911060); notification = bind("Object", "notification", 4023243586);
    add_class(N_STREAM, N_BASE_STREAM, new_stream, free_stream, stream_virtual);
    add_class(N_PLAYBACK, N_BASE_PLAYBACK, new_playback, free_playback, playback_virtual);
    for (const Method& m : METHODS) {
        Name n = name(m.name);
        GDExtensionPropertyInfo f{GDEXTENSION_VARIANT_TYPE_FLOAT, EMPTY_NAME.d, EMPTY_NAME.d, 0, EMPTY_STRING.d, 6};
        GDExtensionPropertyInfo args[5] = {f, f, f, f, f};
        GDExtensionClassMethodArgumentMetadata meta[5]; for (auto& x : meta) x = GDEXTENSION_METHOD_ARGUMENT_METADATA_REAL_IS_DOUBLE;
        GDExtensionClassMethodInfo i{}; i.name = n.d; i.method_userdata = const_cast<Method*>(&m); i.call_func = method_call; i.ptrcall_func = method_ptrcall;
        i.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT; i.has_return_value = true; i.return_value_info = &f; i.return_value_metadata = meta[0];
        i.argument_count = m.argc; i.arguments_info = args; i.arguments_metadata = meta;
        register_method(lib, N_STREAM.d, &i);
    }
}
void deinitialize(void*, GDExtensionInitializationLevel level) {
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
    unregister_class(lib, N_STREAM.d); unregister_class(lib, N_PLAYBACK.d);
}

}  // namespace

extern "C" __declspec(dllexport) GDExtensionBool engine_sim_init(GDExtensionInterfaceGetProcAddress get, GDExtensionClassLibraryPtr l, GDExtensionInitialization* r) {
    lib = l; bool ok = true;
    auto load = [&](auto& f, const char* n) { f = reinterpret_cast<std::remove_reference_t<decltype(f)>>(reinterpret_cast<void*>(get(n))); ok = ok && f; };
    load(name_new, "string_name_new_with_latin1_chars"); load(string_new, "string_new_with_latin1_chars");
    load(construct, "classdb_construct_object3"); load(set_instance, "object_set_instance"); load(ref_set, "ref_set_object");
    load(register_class, "classdb_register_extension_class6"); load(unregister_class, "classdb_unregister_extension_class");
    load(register_method, "classdb_register_extension_class_method"); load(method_bind, "classdb_get_method_bind"); load(ptrcall, "object_method_bind_ptrcall");
    API(GetVariantFromTypeConstructor, vf); API(GetVariantToTypeConstructor, vt);
    load(vf, "get_variant_from_type_constructor"); load(vt, "get_variant_to_type_constructor");
    if (!ok) return false;
    from_float = vf(GDEXTENSION_VARIANT_TYPE_FLOAT); to_float = vt(GDEXTENSION_VARIANT_TYPE_FLOAT);
    r->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE; r->initialize = initialize; r->deinitialize = deinitialize;
    return true;
}
