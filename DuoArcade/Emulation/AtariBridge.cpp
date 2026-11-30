#include "AtariBridge.h"
#include "libretro.h"
#include <vector>
#include <map>
#include <string>
#include <cstring>
#include <cstdio>
#include <cstdarg>
#include <exception>

namespace {
bool initialized = false, loaded = false;
uint16_t buttons = 0;
unsigned width = 0, height = 0;
retro_pixel_format pixelFormat = RETRO_PIXEL_FORMAT_0RGB1555;
std::vector<uint8_t> cartridge;
std::vector<uint32_t> pixels;
std::vector<int16_t> audio;
std::map<std::string, std::string> options;
struct CoreOption {
    std::string key, title, help, defaultValue;
    std::vector<std::pair<std::string, std::string>> choices;
};
std::vector<CoreOption> optionDefinitions;
bool optionsChanged = false;
std::string directory, error;
double frameRate = 60, sampleRate = 31400;

void logMessage(retro_log_level, const char *format, ...) {
    va_list args; va_start(args, format); vfprintf(stderr, format, args); va_end(args);
}
void registerOptions(const retro_core_option_definition *definitions) {
    optionDefinitions.clear();
    for (auto entry = definitions; entry && entry->key; ++entry) {
        CoreOption option;
        option.key = entry->key;
        option.title = entry->desc ? entry->desc : entry->key;
        option.help = entry->info ? entry->info : "";
        option.defaultValue = entry->default_value ? entry->default_value : entry->values[0].value;
        // Preserve this frontend's existing 24-bit display default.
        if (option.key == "stella2014_color_depth") option.defaultValue = "24bit";
        for (auto choice = entry->values; choice->value; ++choice)
            option.choices.emplace_back(choice->value, choice->label ? choice->label : choice->value);
        options[option.key] = option.defaultValue;
        optionDefinitions.push_back(option);
    }
}
bool environment(unsigned command, void *data) {
    switch (command) {
        case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT: {
            auto format = *static_cast<retro_pixel_format *>(data);
            if (format > RETRO_PIXEL_FORMAT_RGB565) return false;
            pixelFormat = format;
            return true;
        }
        case RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION:
            *static_cast<unsigned *>(data) = 1; return true;
        case RETRO_ENVIRONMENT_SET_CORE_OPTIONS:
            registerOptions(static_cast<const retro_core_option_definition *>(data)); return true;
        case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_INTL:
            registerOptions(static_cast<const retro_core_options_intl *>(data)->us); return true;
        case RETRO_ENVIRONMENT_SET_VARIABLES: {
            auto variable = static_cast<const retro_variable *>(data);
            for (; variable && variable->key; ++variable) {
                std::string definition = variable->value ? variable->value : "";
                auto start = definition.find("; ");
                if (start == std::string::npos) continue;
                auto value = definition.substr(start + 2);
                options[variable->key] = value.substr(0, value.find('|'));
            }
            options["stella2014_color_depth"] = "24bit";
            return true;
        }
        case RETRO_ENVIRONMENT_GET_VARIABLE: {
            auto variable = static_cast<retro_variable *>(data);
            auto found = options.find(variable->key ? variable->key : "");
            variable->value = found == options.end() ? nullptr : found->second.c_str();
            return variable->value != nullptr;
        }
        case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE:
            *static_cast<bool *>(data) = optionsChanged; optionsChanged = false; return true;
        case RETRO_ENVIRONMENT_GET_LOG_INTERFACE:
            static_cast<retro_log_callback *>(data)->log = logMessage; return true;
        case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
        case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
            *static_cast<const char **>(data) = directory.c_str(); return true;
        case RETRO_ENVIRONMENT_GET_CAN_DUPE:
            *static_cast<bool *>(data) = true; return true;
        case RETRO_ENVIRONMENT_GET_INPUT_BITMASKS:
            return true;
        case RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS:
        case RETRO_ENVIRONMENT_SET_CONTROLLER_INFO:
        case RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME:
            return true;
        default: return false;
    }
}
void video(const void *data, unsigned w, unsigned h, size_t pitch) {
    if (!data || !w || !h || w > 1024 || h > 1024) return;
    const unsigned bytesPerPixel = pixelFormat == RETRO_PIXEL_FORMAT_XRGB8888 ? 4 : 2;
    if (pitch < w * bytesPerPixel) return;
    width = w; height = h; pixels.resize(w * h);
    for (unsigned y = 0; y < h; ++y) {
        const auto *row = static_cast<const uint8_t *>(data) + y * pitch;
        for (unsigned x = 0; x < w; ++x) {
            uint32_t color;
            if (pixelFormat == RETRO_PIXEL_FORMAT_XRGB8888) {
                memcpy(&color, row + x * 4, 4);
                color |= 0xff000000;
            } else {
                uint16_t value; memcpy(&value, row + x * 2, 2);
                bool rgb565 = pixelFormat == RETRO_PIXEL_FORMAT_RGB565;
                unsigned r = (value >> (rgb565 ? 11 : 10)) & 31;
                unsigned g = (value >> 5) & (rgb565 ? 63 : 31);
                unsigned b = value & 31;
                color = 0xff000000 | ((r * 255 / 31) << 16) |
                    ((g * 255 / (rgb565 ? 63 : 31)) << 8) | (b * 255 / 31);
            }
            pixels[y * w + x] = color;
        }
    }
}
size_t audioBatch(const int16_t *data, size_t frames) {
    if (data && frames <= 4096) audio.insert(audio.end(), data, data + frames * 2);
    return frames;
}
void audioSample(int16_t left, int16_t right) { audio.push_back(left); audio.push_back(right); }
void poll() {}
int16_t input(unsigned port, unsigned device, unsigned, unsigned id) {
    if (port != 0 || device != RETRO_DEVICE_JOYPAD) return 0;
    if (id == RETRO_DEVICE_ID_JOYPAD_MASK) return static_cast<int16_t>(buttons);
    return id < 16 ? ((buttons >> id) & 1) : 0;
}
void initialize() {
    if (initialized) return;
    retro_set_environment(environment);
    retro_set_video_refresh(video);
    retro_set_audio_sample(audioSample);
    retro_set_audio_sample_batch(audioBatch);
    retro_set_input_poll(poll);
    retro_set_input_state(input);
    retro_init();
    initialized = true;
}
}

void DA2600SetDirectory(const char *path) { directory = path ? path : ""; }
bool DA2600Load(const uint8_t *bytes, size_t size) {
    error.clear();
    if (!bytes || size < 2048 || size > 512 * 1024) {
        error = "Choose an uncompressed Atari 2600 ROM between 2 KB and 512 KB."; return false;
    }
    // A streaming MovieCart requires a different loading path; do not accept one as a .bin.
    if (size >= 4 && memcmp(bytes, "MVC\0", 4) == 0) {
        error = "MovieCart streaming files are not supported."; return false;
    }
    try {
        initialize();
        DA2600Unload();
        cartridge.assign(bytes, bytes + size);
        retro_game_info info = { "cartridge.a26", cartridge.data(), cartridge.size(), nullptr };
        loaded = retro_load_game(&info);
        if (!loaded) { error = "Stella could not load this cartridge."; return false; }
        retro_set_controller_port_device(0, RETRO_DEVICE_JOYPAD);
        retro_system_av_info av = {};
        retro_get_system_av_info(&av);
        frameRate = av.timing.fps; sampleRate = av.timing.sample_rate;
        return true;
    } catch (const std::exception &e) {
        error = e.what(); DA2600Unload(); return false;
    } catch (...) {
        error = "The cartridge could not be initialized."; DA2600Unload(); return false;
    }
}
void DA2600Unload() {
    if (initialized) retro_unload_game();
    loaded = false; buttons = 0; width = height = 0;
    cartridge.clear(); pixels.clear(); audio.clear();
}
void DA2600Shutdown() {
    DA2600Unload();
    if (initialized) retro_deinit();
    initialized = false; options.clear(); optionDefinitions.clear(); optionsChanged = false;
}
bool DA2600Run() {
    if (!loaded) return false;
    audio.clear();
    try {
        retro_run();
        retro_system_av_info av = {};
        retro_get_system_av_info(&av);
        if (av.timing.fps > 1 && av.timing.fps < 200) frameRate = av.timing.fps;
        return true;
    } catch (...) {
        error = "Emulation stopped because the cartridge encountered an error."; return false;
    }
}
void DA2600SetInput(uint16_t value) { buttons = value; }
size_t DA2600StateSize() {
    if (!loaded) return 0;
    try {
        const auto size = retro_serialize_size();
        return size <= 4 * 1024 * 1024 ? size : 0;
    } catch (...) { return 0; }
}
bool DA2600SaveState(uint8_t *bytes, size_t size) {
    error.clear();
    try {
        const auto required = DA2600StateSize();
        if (required && bytes && size == required && retro_serialize(bytes, size)) return true;
    } catch (...) {}
    error = "The current game could not be saved.";
    return false;
}
bool DA2600LoadState(const uint8_t *bytes, size_t size) {
    error.clear();
    if (!loaded || !bytes || !size || size > 4 * 1024 * 1024) {
        error = "This save state is invalid."; return false;
    }
    // A failed core load may have changed part of the machine. Keep a rollback
    // snapshot so rejecting a damaged state does not destroy current progress.
    std::vector<uint8_t> backup(DA2600StateSize());
    if (backup.empty() || !DA2600SaveState(backup.data(), backup.size())) return false;
    try {
        if (retro_unserialize(bytes, size)) {
            buttons = 0;
            audio.clear();
            retro_system_av_info av = {};
            retro_get_system_av_info(&av);
            if (av.timing.fps > 1 && av.timing.fps < 200) frameRate = av.timing.fps;
            if (av.timing.sample_rate > 0) sampleRate = av.timing.sample_rate;
            return true;
        }
    } catch (...) {}
    try { retro_unserialize(backup.data(), backup.size()); } catch (...) {}
    error = "The save state could not be restored. Your current game was preserved.";
    return false;
}
const uint32_t *DA2600Pixels() { return pixels.empty() ? nullptr : pixels.data(); }
unsigned DA2600Width() { return width; }
unsigned DA2600Height() { return height; }
const int16_t *DA2600Audio() { return audio.empty() ? nullptr : audio.data(); }
size_t DA2600AudioFrames() { return audio.size() / 2; }
double DA2600FrameRate() { return frameRate; }
double DA2600SampleRate() { return sampleRate; }
const char *DA2600Error() { return error.c_str(); }
unsigned DA2600OptionCount() { initialize(); return static_cast<unsigned>(optionDefinitions.size()); }
const char *DA2600OptionKey(unsigned i) { return i < optionDefinitions.size() ? optionDefinitions[i].key.c_str() : nullptr; }
const char *DA2600OptionTitle(unsigned i) { return i < optionDefinitions.size() ? optionDefinitions[i].title.c_str() : nullptr; }
const char *DA2600OptionHelp(unsigned i) { return i < optionDefinitions.size() ? optionDefinitions[i].help.c_str() : nullptr; }
const char *DA2600OptionDefault(unsigned i) { return i < optionDefinitions.size() ? optionDefinitions[i].defaultValue.c_str() : nullptr; }
unsigned DA2600OptionChoiceCount(unsigned i) { return i < optionDefinitions.size() ? static_cast<unsigned>(optionDefinitions[i].choices.size()) : 0; }
const char *DA2600OptionChoiceValue(unsigned i, unsigned c) { return i < optionDefinitions.size() && c < optionDefinitions[i].choices.size() ? optionDefinitions[i].choices[c].first.c_str() : nullptr; }
const char *DA2600OptionChoiceLabel(unsigned i, unsigned c) { return i < optionDefinitions.size() && c < optionDefinitions[i].choices.size() ? optionDefinitions[i].choices[c].second.c_str() : nullptr; }
const char *DA2600GetOption(const char *key) {
    initialize();
    auto found = options.find(key ? key : "");
    return found == options.end() ? nullptr : found->second.c_str();
}
bool DA2600SetOption(const char *key, const char *value) {
    initialize();
    if (!key || !value) return false;
    for (const auto &option : optionDefinitions) {
        if (option.key != key) continue;
        for (const auto &choice : option.choices) {
            if (choice.first != value) continue;
            if (options[key] != value) { options[key] = value; optionsChanged = true; }
            return true;
        }
    }
    return false;
}
