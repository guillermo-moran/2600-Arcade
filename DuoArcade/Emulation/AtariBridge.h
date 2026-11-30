#ifndef DUO_ATARI_BRIDGE_H
#define DUO_ATARI_BRIDGE_H
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#ifdef __cplusplus
extern "C" {
#endif
// All calls are serialized by the frontend. Stella is a single-instance core.
void DA2600SetDirectory(const char *path);
bool DA2600Load(const uint8_t *bytes, size_t size);
void DA2600Unload(void);
void DA2600Shutdown(void);
bool DA2600Run(void);
size_t DA2600StateSize(void);
bool DA2600SaveState(uint8_t *bytes, size_t size);
bool DA2600LoadState(const uint8_t *bytes, size_t size);
void DA2600SetInput(uint16_t buttons);
const uint32_t *DA2600Pixels(void);
unsigned DA2600Width(void);
unsigned DA2600Height(void);
const int16_t *DA2600Audio(void);
size_t DA2600AudioFrames(void);
double DA2600FrameRate(void);
double DA2600SampleRate(void);
const char *DA2600Error(void);
unsigned DA2600OptionCount(void);
const char *DA2600OptionKey(unsigned index);
const char *DA2600OptionTitle(unsigned index);
const char *DA2600OptionHelp(unsigned index);
const char *DA2600OptionDefault(unsigned index);
unsigned DA2600OptionChoiceCount(unsigned index);
const char *DA2600OptionChoiceValue(unsigned index, unsigned choice);
const char *DA2600OptionChoiceLabel(unsigned index, unsigned choice);
const char *DA2600GetOption(const char *key);
bool DA2600SetOption(const char *key, const char *value);
#ifdef __cplusplus
}
#endif
#endif
