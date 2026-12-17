// Windows and Linux implementation of the device.dart ABI. The callback copies
// available stereo frames into an output buffer pre-silenced by miniaudio.
#define MA_NO_ENGINE
#define MA_NO_RESOURCE_MANAGER
#define MA_NO_NODE_GRAPH
#define MA_NO_DECODING
#define MA_NO_ENCODING
#define MA_NO_GENERATION
#define MA_NO_NULL
#define MINIAUDIO_IMPLEMENTATION
#include "miniaudio.h"
#include <atomic>
#include <cstdint>
#include <cstring>
#include <memory>
#include <new>

#ifdef _WIN32
#define EXPORT extern "C" __declspec(dllexport)
#else
#define EXPORT extern "C" __attribute__((visibility("default")))
#endif

struct Output {
  ma_device device;
  ma_pcm_rb queue;
  std::atomic<int64_t> played{0};
  std::atomic<int> underruns{0};
  int64_t length;
  int64_t written = 0;  // Producer only.
#ifdef _WIN32
  ma_thread owner;
  ma_event request;
  ma_event reply;
  ma_device_config config;
  ma_result result;
  bool closing = false;
#endif
};

#ifdef _WIN32
// miniaudio initializes COM on the thread that opens its context. Dart can
// prepare in another isolate, so pair init and uninit on one native thread.
// The audio callback never waits on these control events.
static ma_thread_result MA_THREADCALL runDevice(void* data) {
  auto* output = static_cast<Output*>(data);
  output->result = ma_device_init(nullptr, &output->config, &output->device);
  ma_event_signal(&output->reply);
  if (output->result != MA_SUCCESS) return 0;
  for (;;) {
    ma_event_wait(&output->request);
    if (output->closing) break;
    output->result = ma_device_start(&output->device);
    ma_event_signal(&output->reply);
  }
  ma_device_uninit(&output->device);
  return 0;
}

static void joinDevice(Output* output) {
  ma_thread_wait(&output->owner);
  ma_event_uninit(&output->reply);
  ma_event_uninit(&output->request);
}

static ma_result openDevice(Output* output, const ma_device_config& config) {
  output->config = config;
  auto result = ma_event_init(&output->request);
  if (result != MA_SUCCESS) return result;
  result = ma_event_init(&output->reply);
  if (result == MA_SUCCESS) {
    result = ma_thread_create(&output->owner, ma_thread_priority_normal, 0,
                              runDevice, output, nullptr);
    if (result == MA_SUCCESS) {
      ma_event_wait(&output->reply);
      if (output->result != MA_SUCCESS) joinDevice(output);
      return output->result;
    }
    ma_event_uninit(&output->reply);
  }
  ma_event_uninit(&output->request);
  return result;
}
#endif

static void consume(ma_device* device, void* data, const void*, ma_uint32 frames) {
  auto* output = static_cast<Output*>(device->pUserData);
  auto* dest = static_cast<float*>(data);
  while (frames) {
    ma_uint32 count = frames;
    void* samples = nullptr;
    ma_pcm_rb_acquire_read(&output->queue, &count, &samples);
    if (!count) {
      if (output->played < output->length) ++output->underruns;
      break;
    }
    std::memcpy(dest, samples, count * 2 * sizeof(float));
    ma_pcm_rb_commit_read(&output->queue, count);
    output->played += count;
    dest += count * 2;
    frames -= count;
  }
}

EXPORT Output* cantus_open(int rate, int capacity, int64_t length, int* status) {
  *status = MA_INVALID_ARGS;
  if (capacity <= 0 || capacity > 192000 || length < 0) return nullptr;
  std::unique_ptr<Output> output(new (std::nothrow) Output());
  if (!output) {
    *status = MA_OUT_OF_MEMORY;
    return nullptr;
  }
  output->length = length;
  *status = ma_pcm_rb_init(ma_format_f32, 2, capacity, nullptr, nullptr,
                           &output->queue);
  if (*status != MA_SUCCESS) return nullptr;
  auto config = ma_device_config_init(ma_device_type_playback);
  config.playback.format = ma_format_f32;
  config.playback.channels = 2;
  config.sampleRate = rate;
  config.dataCallback = consume;
  config.pUserData = output.get();
#ifdef _WIN32
  *status = openDevice(output.get(), config);
#else
  *status = ma_device_init(nullptr, &config, &output->device);
#endif
  if (*status != MA_SUCCESS) {
    ma_pcm_rb_uninit(&output->queue);
    return nullptr;
  }
  return output.release();
}

EXPORT int cantus_write(Output* output, const float* data, int frames) {
  // Reject the entire block before publishing any part of a wrapping write.
  if (frames < 0 || frames > output->length - output->written ||
      static_cast<ma_uint32>(frames) > ma_pcm_rb_available_write(&output->queue)) {
    return 0;
  }
  while (frames) {
    ma_uint32 count = frames;
    void* samples = nullptr;
    ma_pcm_rb_acquire_write(&output->queue, &count, &samples);
    if (!count) return 0;
    std::memcpy(samples, data, count * 2 * sizeof(float));
    ma_pcm_rb_commit_write(&output->queue, count);
    output->written += count;
    data += count * 2;
    frames -= count;
  }
  return 1;
}

EXPORT int cantus_start(Output* output) {
#ifdef _WIN32
  ma_event_signal(&output->request);
  ma_event_wait(&output->reply);
  return output->result;
#else
  return ma_device_start(&output->device);
#endif
}

EXPORT int64_t cantus_played(Output* output) {
  return output->played.load();
}

EXPORT int cantus_error(Output* output) {
  return ma_device_is_started(&output->device) ? MA_SUCCESS : MA_DEVICE_NOT_STARTED;
}

EXPORT int cantus_underruns(Output* output) {
  return output->underruns.load();
}

EXPORT void cantus_close(Output* output) {
#ifdef _WIN32
  output->closing = true;
  ma_event_signal(&output->request);
  joinDevice(output);
#else
  ma_device_uninit(&output->device);
#endif
  ma_pcm_rb_uninit(&output->queue);
  delete output;
}
