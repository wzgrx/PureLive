#ifndef PURELIVE_TINYASR_H
#define PURELIVE_TINYASR_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define PL_TINYASR_ABI_VERSION 1u

typedef struct PlTinyAsrModel PlTinyAsrModel;
typedef struct PlTinyLidModel PlTinyLidModel;

/* Pass NUL-terminated UTF-8 strings and distinct writable buffers with capacities
 * including the terminator. Error buffers are optional. Keep handles alive until
 * all concurrent calls finish, then free each handle once. Free accepts NULL.
 * Signed results count bytes written excluding NUL, or -1 on error, -2 on panic.
 * Audio is mono 16 kHz float PCM. Only the first 30 seconds are processed. */
uint32_t pl_tinyasr_abi_version(void);
uint32_t pl_tinyasr_engine_version(void);

PlTinyAsrModel* pl_tinyasr_model_load(const char* tzf_path, uint32_t threads, char* err_buf, size_t err_cap);
void pl_tinyasr_model_free(PlTinyAsrModel* model);
size_t pl_tinyasr_model_lang_count(const PlTinyAsrModel* model);
int32_t pl_tinyasr_model_lang_code(const PlTinyAsrModel* model, size_t index, char* out_buf, size_t out_cap);

/* Phrases may be NULL. Text and language codes truncate at UTF-8 boundaries.
 * With zero samples, pcm may be NULL and the result is empty. */
int32_t pl_tinyasr_decode_segment(const PlTinyAsrModel* model, const char* lang, const float* pcm,
    size_t n_samples, uint32_t beam, const char* phrases_newline_sep, float context_score, uint8_t final_punct,
    char* out_buf, size_t out_cap, char* err_buf, size_t err_cap);

PlTinyLidModel* pl_tinylid_load_file(const char* lid_path, uint32_t threads, char* err_buf, size_t err_cap);
void pl_tinylid_free(PlTinyLidModel* model);

/* Candidates may be NULL. A buffer too small for complete JSON returns -1. */
int32_t pl_tinylid_predict_speech(const PlTinyLidModel* model, const float* speech_pcm, size_t n_samples,
    const char* candidates_csv, uint8_t exact_mode, char* out_json_buf, size_t out_json_cap,
    char* err_buf, size_t err_cap);

#ifdef __cplusplus
}
#endif
#endif
