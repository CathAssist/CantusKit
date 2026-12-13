// One producer (the Dart isolate), one consumer (the audio device).
// Only copy interleaved float PCM in the real-time callbacks. No allocation,
// locks, Dart callbacks or timekeeping based on timer ticks.
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#if defined(__APPLE__)
#include <TargetConditionals.h>
#include <AudioToolbox/AudioToolbox.h>
#elif defined(__ANDROID__)
#include <aaudio/AAudio.h>
#include <dlfcn.h>
#endif

#define EXPORT __attribute__((visibility("default"), used))
typedef struct {
    _Atomic int64_t written, played;
    _Atomic int error, underruns;
    int capacity;
    int64_t length;
#if defined(__APPLE__)
    AudioUnit unit;
#elif defined(__ANDROID__)
    void *library;
    AAudioStream *stream;
    aaudio_result_t (*start)(AAudioStream *);
    aaudio_result_t (*stop)(AAudioStream *);
    aaudio_result_t (*close)(AAudioStream *);
#endif
    float samples[];
} Device;

static void copy_frames(Device *d, int64_t at, float *data, int frames, int write) {
    int from = at % d->capacity;
    int first = d->capacity - from;
    if (first > frames) first = frames;
    size_t stride = 2 * sizeof(float);
    if (write) {
        memcpy(d->samples + from * 2, data, first * stride);
        memcpy(d->samples, data + first * 2, (frames - first) * stride);
    } else {
        memcpy(data, d->samples + from * 2, first * stride);
        memcpy(data + first * 2, d->samples, (frames - first) * stride);
    }
}

static void consume(Device *d, float *data, int count) {
    int64_t at = atomic_load(&d->played);
    int available = (int)(atomic_load(&d->written) - at);
    int frames = available < count ? available : count;
    copy_frames(d, at, data, frames, 0);
    if (frames < count) {
        memset(data + frames * 2, 0, (count - frames) * 2 * sizeof(float));
        // On starvation insert silence without advancing the score.
        if (at + frames < d->length) atomic_fetch_add(&d->underruns, 1);
    }
    atomic_store(&d->played, at + frames);
}

#if defined(__APPLE__)
static OSStatus render(void *ctx, AudioUnitRenderActionFlags *flags,
                       const AudioTimeStamp *time, UInt32 bus, UInt32 frames,
                       AudioBufferList *out) {
    (void)flags; (void)time; (void)bus;
    if (!out || out->mNumberBuffers != 1 || !out->mBuffers[0].mData ||
        out->mBuffers[0].mDataByteSize < frames * 2 * sizeof(float)) {
        atomic_store(&((Device *)ctx)->error, kAudio_ParamError);
        return kAudio_ParamError;
    }
    consume(ctx, out->mBuffers[0].mData, (int)frames);
    return noErr;
}

static int configure(Device *d, int rate) {
    AudioComponentDescription desc = {
        .componentType = kAudioUnitType_Output,
#if TARGET_OS_OSX
        .componentSubType = kAudioUnitSubType_DefaultOutput,
#else
        .componentSubType = kAudioUnitSubType_RemoteIO,
#endif
        .componentManufacturer = kAudioUnitManufacturer_Apple
    };
    AudioComponent component = AudioComponentFindNext(NULL, &desc);
    if (!component) return -1;
    OSStatus result = AudioComponentInstanceNew(component, &d->unit);
    if (result) return result;
    AudioStreamBasicDescription format = {
        .mSampleRate = rate, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagsNativeFloatPacked,
        .mBytesPerPacket = 8, .mFramesPerPacket = 1, .mBytesPerFrame = 8,
        .mChannelsPerFrame = 2, .mBitsPerChannel = 32
    };
    result = AudioUnitSetProperty(d->unit, kAudioUnitProperty_StreamFormat,
        kAudioUnitScope_Input, 0, &format, sizeof(format));
    if (result) return result;
    AURenderCallbackStruct callback = { render, d };
    result = AudioUnitSetProperty(d->unit, kAudioUnitProperty_SetRenderCallback,
        kAudioUnitScope_Input, 0, &callback, sizeof(callback));
    return result ? result : AudioUnitInitialize(d->unit);
}

EXPORT int cantus_start(Device *d) { return AudioOutputUnitStart(d->unit); }

static void shutdown_device(Device *d) {
    if (d->unit) {
        AudioOutputUnitStop(d->unit);
        AudioUnitUninitialize(d->unit);
        AudioComponentInstanceDispose(d->unit);
    }
}

#elif defined(__ANDROID__)
static aaudio_data_callback_result_t render(AAudioStream *stream, void *ctx,
                                             void *data, int32_t frames) {
    (void)stream;
    consume(ctx, data, frames);
    return AAUDIO_CALLBACK_RESULT_CONTINUE;
}

static void disconnected(AAudioStream *stream, void *ctx, aaudio_result_t error) {
    (void)stream;
    atomic_store(&((Device *)ctx)->error, error);
}

// Resolve AAudio at runtime so an app with a lower minimum SDK can still
// load the package and use offline rendering on Android releases before 8.
static int configure(Device *d, int rate) {
    d->library = dlopen("libaaudio.so", RTLD_NOW | RTLD_LOCAL);
    if (!d->library) return -1;
#define LOAD(ret, name, ...) \
    ret (*name)(__VA_ARGS__) = dlsym(d->library, "AAudio" #name); \
    if (!name) return -1
    LOAD(aaudio_result_t, _createStreamBuilder, AAudioStreamBuilder **);
    LOAD(void, StreamBuilder_setFormat, AAudioStreamBuilder *, aaudio_format_t);
    LOAD(void, StreamBuilder_setSampleRate, AAudioStreamBuilder *, int32_t);
    LOAD(void, StreamBuilder_setChannelCount, AAudioStreamBuilder *, int32_t);
    LOAD(void, StreamBuilder_setDataCallback, AAudioStreamBuilder *, AAudioStream_dataCallback, void *);
    LOAD(void, StreamBuilder_setErrorCallback, AAudioStreamBuilder *, AAudioStream_errorCallback, void *);
    LOAD(aaudio_result_t, StreamBuilder_openStream, AAudioStreamBuilder *, AAudioStream **);
    LOAD(aaudio_result_t, StreamBuilder_delete, AAudioStreamBuilder *);
    LOAD(aaudio_result_t, Stream_requestStart, AAudioStream *);
    LOAD(aaudio_result_t, Stream_requestStop, AAudioStream *);
    LOAD(aaudio_result_t, Stream_close, AAudioStream *);
#undef LOAD
    d->start = Stream_requestStart;
    d->stop = Stream_requestStop;
    d->close = Stream_close;
    AAudioStreamBuilder *b = NULL;
    int result = _createStreamBuilder(&b);
    if (result) return result;
    StreamBuilder_setFormat(b, AAUDIO_FORMAT_PCM_FLOAT);
    StreamBuilder_setChannelCount(b, 2);
    StreamBuilder_setSampleRate(b, rate);
    StreamBuilder_setDataCallback(b, render, d);
    StreamBuilder_setErrorCallback(b, disconnected, d);
    result = StreamBuilder_openStream(b, &d->stream);
    StreamBuilder_delete(b);
    return result;
}

EXPORT int cantus_start(Device *d) { return d->start(d->stream); }

static void shutdown_device(Device *d) {
    if (d->stream) {
        d->stop(d->stream);
        d->close(d->stream);
    }
    if (d->library) dlclose(d->library);
}
#endif

EXPORT void cantus_close(Device *d) {
    shutdown_device(d);
    free(d);
}

EXPORT Device *cantus_open(int rate, int frames, int64_t length, int *status) {
    *status = -1;
    if (frames <= 0 || frames > 192000 || length < 0) return NULL;
    Device *d = calloc(1, sizeof(Device) + frames * 2 * sizeof(float));
    if (!d) return NULL;
    atomic_init(&d->written, 0);
    atomic_init(&d->played, 0);
    atomic_init(&d->error, 0);
    atomic_init(&d->underruns, 0);
    d->capacity = frames;
    d->length = length;
    *status = configure(d, rate);
    if (*status) {
        cantus_close(d);
        return NULL;
    }
    return d;
}

EXPORT int cantus_write(Device *d, float *data, int frames) {
    int64_t at = atomic_load(&d->written);
    if (frames < 0 || frames > d->capacity - (at - atomic_load(&d->played))
        || frames > d->length - at) return 0;
    copy_frames(d, at, data, frames, 1);
    atomic_store(&d->written, at + frames);
    return 1;
}

EXPORT int64_t cantus_played(Device *d) { return atomic_load(&d->played); }
EXPORT int cantus_error(Device *d) { return atomic_load(&d->error); }
EXPORT int cantus_underruns(Device *d) { return atomic_load(&d->underruns); }
