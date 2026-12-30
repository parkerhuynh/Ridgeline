#include <stdint.h>
/// Loads the voice engine and model from a folder. NULL when that fails.
void *voice_open(const char *engine, const char *model, const char *voices, const char *tokens, const char *data, const char *lang);
/// Speaks into memory. Returns 0 and leaves everything empty on failure. Free `*audio` with voice_free.
int32_t voice_make(void *voice, const char *text, int32_t speaker, float speed, const void **audio, const float **samples, int32_t *count, int32_t *rate);
void voice_free(void *voice, const void *audio);

/// Loads the part of the same engine that tells voices apart. NULL when that fails.
void *print_open(const char *engine, const char *model);
/// Turns speech into numbers that describe who is speaking. Returns how many were written to `out`, 0 on failure or when there is too little sound.
int32_t print_make(void *print, const float *samples, int32_t count, int32_t rate, float *out, int32_t room);
