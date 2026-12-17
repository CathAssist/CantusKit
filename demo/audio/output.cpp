// PCM sink for the Windows and Linux demo. The device callback only copies
// available stereo frames. miniaudio pre-silences the output on each call.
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
};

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

EXPORT Output* preview_open(int rate, int capacity, int64_t length) {
  auto output = std::make_unique<Output>();
  output->length = length;
  if (ma_pcm_rb_init(ma_format_f32, 2, capacity, nullptr, nullptr,
                     &output->queue) != MA_SUCCESS) return nullptr;
  auto config = ma_device_config_init(ma_device_type_playback);
  config.playback.format = ma_format_f32;
  config.playback.channels = 2;
  config.sampleRate = rate;
  config.dataCallback = consume;
  config.pUserData = output.get();
  if (ma_device_init(nullptr, &config, &output->device) != MA_SUCCESS) {
    ma_pcm_rb_uninit(&output->queue);
    return nullptr;
  }
  return output.release();
}

EXPORT int preview_write(Output* output, const float* data, ma_uint32 frames) {
  while (frames) {
    ma_uint32 count = frames;
    void* samples = nullptr;
    ma_pcm_rb_acquire_write(&output->queue, &count, &samples);
    if (!count) return -1;
    std::memcpy(samples, data, count * 2 * sizeof(float));
    ma_pcm_rb_commit_write(&output->queue, count);
    data += count * 2;
    frames -= count;
  }
  return 0;
}

EXPORT int preview_start(Output* output) {
  return ma_device_start(&output->device);
}

EXPORT int64_t preview_played(Output* output) {
  return ma_device_is_started(&output->device) ? output->played.load() : -1;
}

EXPORT int preview_underruns(Output* output) {
  return output->underruns.load();
}

EXPORT void preview_close(Output* output) {
  ma_device_uninit(&output->device);
  ma_pcm_rb_uninit(&output->queue);
  delete output;
}
