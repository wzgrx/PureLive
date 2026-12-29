#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32)
#define PL_LLAMA_API __declspec(dllexport)
#elif defined(__GNUC__) || defined(__clang__)
#define PL_LLAMA_API __attribute__((visibility("default")))
#else
#define PL_LLAMA_API
#endif

typedef struct pl_llama_handle pl_llama_handle;

typedef void (*pl_llama_token_cb)(const char* utf8_chunk, int32_t byte_len, void* user_data);

typedef enum pl_llama_finish_reason {
  PL_LLAMA_FINISH_STOP = 0,
  PL_LLAMA_FINISH_LENGTH = 1,
  PL_LLAMA_FINISH_BUFFER_CLIPPED = 2,
  PL_LLAMA_FINISH_CANCELLED = 3,
  PL_LLAMA_FINISH_ERROR = 4
} pl_llama_finish_reason;

/// Loads a GGUF translation model via mmap with a resident context for low-latency inference.
/// Returns NULL on error and writes a UTF-8 diagnostic into err_buf when non-null.
PL_LLAMA_API pl_llama_handle* pl_llama_init(
    const char* model_path,
    int32_t n_threads,
    int32_t n_ctx,
    char* err_buf,
    int32_t err_buf_len);

/// Runs greedy/low-penalty generation on prompt_utf8 with automatic KV-cache prefix reuse,
/// UTF-8-safe incremental token callbacks, and cooperative cancellation via *cancel_flag != 0.
///
/// Return values:
/// - >= 0: byte length of the final UTF-8 string written into out_buf (null-terminated)
/// - -2: cancelled cooperatively via cancel_flag
/// - < 0 (other): failure code
PL_LLAMA_API int32_t pl_llama_generate_stream(
    pl_llama_handle* handle,
    const char* prompt_utf8,
    int32_t max_tokens,
    volatile int32_t* cancel_flag,
    pl_llama_token_cb token_cb,
    void* user_data,
    char* out_buf,
    int32_t out_buf_len);

/// As above, with optional double-newline stopping and an optional pl_llama_finish_reason output.
/// The legacy entry point enables double-newline stopping.
PL_LLAMA_API int32_t pl_llama_generate_stream_ex(
    pl_llama_handle* handle,
    const char* prompt_utf8,
    int32_t max_tokens,
    volatile int32_t* cancel_flag,
    pl_llama_token_cb token_cb,
    void* user_data,
    char* out_buf,
    int32_t out_buf_len,
    int32_t stop_on_double_newline,
    int32_t* out_finish_reason);

/// Clears KV cache state without unloading mmap model weights.
PL_LLAMA_API void pl_llama_reset_cache(pl_llama_handle* handle);

/// Signals process/VM shutdown so all in-flight generations abort immediately
/// and never invoke Dart FFI token callbacks after isolate/VM teardown.
PL_LLAMA_API void pl_llama_set_shutdown(void);

/// Releases all native resources associated with handle.
PL_LLAMA_API void pl_llama_free(pl_llama_handle* handle);

#ifdef __cplusplus
}
#endif
