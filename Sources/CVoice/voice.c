#include "CVoice.h"
#include <dlfcn.h>
#include <stdlib.h>

// The interface of sherpa-onnx 1.13.8 (Apache 2.0, github.com/k2-fsa/sherpa-onnx), as far as Vantage uses it.
// The layout belongs to exactly that version: the app only installs that one.
typedef struct { const char *a[4]; float f[3]; const char *b; } Vits;
typedef struct { const char *a[5]; float f[2]; const char *b; } Matcha;
typedef struct { const char *model, *voices, *tokens, *data_dir; float length_scale; const char *dict_dir, *lexicon, *lang; } Kokoro;
typedef struct { const char *a[4]; float f; } Kitten;
typedef struct { const char *a[6]; float f[4]; } Zipvoice;
typedef struct { const char *a[7]; int32_t n; } Pocket;
typedef struct { const char *a[7]; } Supertonic;
typedef struct {
    Vits vits; int32_t num_threads, debug; const char *provider; Matcha matcha; Kokoro kokoro; Kitten kitten; Zipvoice zipvoice; Pocket pocket; Supertonic supertonic;
} ModelConfig;
typedef struct { ModelConfig model; const char *rule_fsts; int32_t max_num_sentences; const char *rule_fars; float silence_scale; } Config;
typedef struct { const float *samples; int32_t n, sample_rate; } Audio;

typedef struct {
    const void *tts;
    const Audio *(*make)(const void *, const char *, int32_t, float);
    void (*destroy)(const Audio *);
} Voice;

void *voice_open(const char *engine, const char *model, const char *voices, const char *tokens, const char *data, const char *lang) {
    void *lib = dlopen(engine, RTLD_NOW | RTLD_LOCAL);
    if (!lib) return NULL;
    const void *(*create)(const Config *) = dlsym(lib, "SherpaOnnxCreateOfflineTts");
    Voice v = { NULL, dlsym(lib, "SherpaOnnxOfflineTtsGenerate"), dlsym(lib, "SherpaOnnxDestroyOfflineTtsGeneratedAudio") };
    if (!create || !v.make || !v.destroy) return NULL;
    Config c = {0};
    c.model.kokoro = (Kokoro){ model, voices, tokens, data, 1, NULL, NULL, lang };
    c.model.num_threads = 2; // more is no faster, and the language model is still writing
    c.max_num_sentences = 1;
    c.silence_scale = 0.2f;
    if (!(v.tts = create(&c))) return NULL;
    Voice *out = malloc(sizeof v);
    if (out) *out = v;
    return out;
}

int32_t voice_make(void *voice, const char *text, int32_t speaker, float speed, const void **audio, const float **samples, int32_t *count, int32_t *rate) {
    Voice *v = voice;
    const Audio *a = v->make(v->tts, text, speaker, speed);
    if (!a) return 0;
    if (a->n <= 0 || !a->samples) { v->destroy(a); return 0; }
    *audio = a; *samples = a->samples; *count = a->n; *rate = a->sample_rate;
    return 1;
}

void voice_free(void *voice, const void *audio) { ((Voice *)voice)->destroy(audio); }

typedef struct { const char *model; int32_t num_threads, debug; const char *provider; } PrintConfig;
typedef struct {
    const void *maker;
    int32_t dim;
    const void *(*stream)(const void *);
    void (*feed)(const void *, int32_t, const float *, int32_t);
    void (*end)(const void *);
    int32_t (*ready)(const void *, const void *);
    const float *(*compute)(const void *, const void *);
    void (*free_print)(const float *);
    void (*free_stream)(const void *);
} Print;

void *print_open(const char *engine, const char *model) {
    void *lib = dlopen(engine, RTLD_NOW | RTLD_LOCAL);
    if (!lib) return NULL;
    const void *(*create)(const PrintConfig *) = dlsym(lib, "SherpaOnnxCreateSpeakerEmbeddingExtractor");
    int32_t (*dim)(const void *) = dlsym(lib, "SherpaOnnxSpeakerEmbeddingExtractorDim");
    Print p = {
        NULL, 0,
        dlsym(lib, "SherpaOnnxSpeakerEmbeddingExtractorCreateStream"), dlsym(lib, "SherpaOnnxOnlineStreamAcceptWaveform"),
        dlsym(lib, "SherpaOnnxOnlineStreamInputFinished"), dlsym(lib, "SherpaOnnxSpeakerEmbeddingExtractorIsReady"),
        dlsym(lib, "SherpaOnnxSpeakerEmbeddingExtractorComputeEmbedding"), dlsym(lib, "SherpaOnnxSpeakerEmbeddingExtractorDestroyEmbedding"),
        dlsym(lib, "SherpaOnnxDestroyOnlineStream"),
    };
    if (!create || !dim || !p.stream || !p.feed || !p.end || !p.ready || !p.compute || !p.free_print || !p.free_stream) return NULL;
    PrintConfig c = { model, 1, 0, "cpu" };
    if (!(p.maker = create(&c))) return NULL;
    p.dim = dim(p.maker);
    Print *out = malloc(sizeof p);
    if (out) *out = p;
    return out;
}

int32_t print_make(void *print, const float *samples, int32_t count, int32_t rate, float *out, int32_t room) {
    Print *p = print;
    if (count <= 0 || p->dim > room) return 0;
    const void *s = p->stream(p->maker);
    if (!s) return 0;
    p->feed(s, rate, samples, count);
    p->end(s);
    int32_t made = 0;
    if (p->ready(p->maker, s)) {
        const float *v = p->compute(p->maker, s);
        if (v) { for (; made < p->dim; made++) out[made] = v[made]; p->free_print(v); }
    }
    p->free_stream(s);
    return made;
}
