#include "AtariBridge.h"
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iterator>
#include <vector>
#include <set>
#include <cstdint>
static void check(bool value, const char *message) {
    if (!value) { fprintf(stderr, "FAIL: %s (%s)\n", message, DA2600Error()); std::exit(1); }
}
static uint64_t videoHash() {
    uint64_t hash = 1469598103934665603ULL;
    const uint32_t *pixels = DA2600Pixels();
    for (unsigned i = 0; i < DA2600Width() * DA2600Height(); ++i) hash = (hash ^ pixels[i]) * 1099511628211ULL;
    return hash;
}
int main(int argc, char **argv) {
    check(argc == 2, "diagnostic path");
    std::ifstream file(argv[1], std::ios::binary);
    std::vector<uint8_t> rom((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
    DA2600SetDirectory("/tmp");
    check(!DA2600Run(), "running without cartridge is safe");
    check(!DA2600Load(nullptr, 0), "reject empty ROM");
    check(!DA2600Load(rom.data(), 1024), "reject undersized ROM");
    for (int pass = 0; pass < 3; ++pass) {
        check(DA2600Load(rom.data(), rom.size()), "load original cartridge");
        for (int i = 0; i < 120; ++i) check(DA2600Run(), "run warmup");
        check(DA2600Width() == 160 && DA2600Height() > 100, "TIA framebuffer dimensions");
        check(DA2600FrameRate() > 45 && DA2600FrameRate() < 65, "NTSC/PAL pacing metadata");
        check(DA2600SampleRate() == 31400, "audio sample rate");
        check(DA2600AudioFrames() > 400 && DA2600AudioFrames() < 800, "audio frames generated");
        const auto idle = videoHash();
        DA2600SetInput(1 << 7);  // right
        for (int i = 0; i < 5; ++i) check(DA2600Run(), "right input");
        check(videoHash() != idle, "joystick reaches RIOT input");
        DA2600SetInput(1);  // fire
        for (int i = 0; i < 5; ++i) check(DA2600Run(), "fire input");
        check(videoHash() != idle, "fire reaches TIA input");
        std::set<int16_t> audio;
        for (size_t i = 0; i < DA2600AudioFrames() * 2; ++i) audio.insert(DA2600Audio()[i]);
        check(audio.size() > 1, "fire produces a varying audio signal");
        DA2600SetInput(0);
        for (int i = 0; i < 5; ++i) check(DA2600Run(), "release input");
        check(videoHash() == idle, "input release restores frame");
        check(!DA2600Load(rom.data(), 1024), "invalid load preserves valid running cartridge");
        check(DA2600Run(), "run after invalid load");
        printf("PASS lifecycle %d: %ux%u, %.3f fps, %zu audio frames\n", pass + 1, DA2600Width(), DA2600Height(), DA2600FrameRate(), DA2600AudioFrames());
        DA2600Unload();
        check(!DA2600Run(), "run after unload is safe");
    }
    DA2600Shutdown();
    check(DA2600Load(rom.data(), rom.size()), "reinitialize after shutdown");
    check(DA2600Run(), "run after reinitialization");
    DA2600Shutdown();
    puts("All emulator smoke checks passed.");
}
