#include "purelive_llama.h"

#include "llama.h"

#include <algorithm>
#include <atomic>
#include <condition_variable>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

#if defined(_MSC_VER)
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#endif

namespace {

std::once_flag g_backend_once;
std::atomic<bool> g_process_shutting_down{false};
std::mutex g_shutdown_mu;
std::condition_variable g_shutdown_cv;
size_t g_active_generations = 0;
thread_local bool t_in_generation = false;

// DllMain and atexit must never lock or wait for worker threads.
void mark_process_shutdown() {
  g_process_shutting_down.store(true, std::memory_order_release);
}

struct GenerationGuard {
  bool active = false;
  const bool was_in_generation = t_in_generation;

  GenerationGuard() {
    std::lock_guard<std::mutex> lock(g_shutdown_mu);
    if (g_process_shutting_down.load(std::memory_order_acquire)) return;
    ++g_active_generations;
    t_in_generation = true;
    active = true;
  }

  GenerationGuard(const GenerationGuard&) = delete;
  GenerationGuard& operator=(const GenerationGuard&) = delete;

  ~GenerationGuard() {
    if (!active) return;
    t_in_generation = was_in_generation;
    std::lock_guard<std::mutex> lock(g_shutdown_mu);
    if (--g_active_generations == 0) g_shutdown_cv.notify_all();
  }
};

void quiet_llama_log(enum ggml_log_level level, const char* text, void* user_data) {
  (void)level;
  (void)text;
  (void)user_data;
}

void write_err(char* buf, int32_t len, const char* msg) {
  if (!buf || len <= 0 || !msg) return;
  std::snprintf(buf, static_cast<size_t>(len), "%s", msg);
}

// Positive width for a scalar, zero for an incomplete suffix, -1 for malformed input.
int utf8_width(const unsigned char* p, size_t n) {
  const unsigned char lead = p[0];
  if (lead <= 0x7F) return 1;
  if (lead < 0xC2 || lead > 0xF4) return -1;
  const int width = lead < 0xE0 ? 2 : lead < 0xF0 ? 3 : 4;
  for (int i = 1; i < width; ++i) {
    if (static_cast<size_t>(i) >= n) return 0;
    const unsigned char c = p[i];
    if ((c & 0xC0) != 0x80) return -1;
    if (i == 1 && ((lead == 0xE0 && c < 0xA0) || (lead == 0xED && c >= 0xA0) ||
                   (lead == 0xF0 && c < 0x90) || (lead == 0xF4 && c >= 0x90))) return -1;
  }
  return width;
}

size_t valid_utf8_prefix_len(const std::string& s) {
  size_t i = 0;
  while (i < s.size()) {
    const int width = utf8_width(reinterpret_cast<const unsigned char*>(s.data() + i), s.size() - i);
    if (width <= 0) break;
    i += width;
  }
  return i;
}

// Keep incomplete bytes for the next piece. Drop malformed bytes and resume at the next possible lead.
void append_utf8(std::string& pending, std::string& ready) {
  size_t i = 0;
  while (i < pending.size()) {
    const int width = utf8_width(reinterpret_cast<const unsigned char*>(pending.data() + i), pending.size() - i);
    if (width == 0) break;
    if (width > 0) ready.append(pending, i, width);
    i += width > 0 ? width : 1;
  }
  pending.erase(0, i);
}

struct AbortContext {
  volatile int32_t* cancel_flag = nullptr;
};

inline int32_t load_cancel_flag(volatile int32_t* flag) {
  if (!flag) return 0;
#if defined(_MSC_VER)
  return static_cast<int32_t>(InterlockedOr(reinterpret_cast<volatile LONG*>(flag), 0));
#else
  return __atomic_load_n(flag, __ATOMIC_RELAXED);
#endif
}

bool abort_callback(void* data) {
  if (g_process_shutting_down.load(std::memory_order_acquire)) return true;
  if (!data) return false;
  auto* ctx = static_cast<AbortContext*>(data);
  return load_cancel_flag(ctx->cancel_flag) != 0;
}

bool is_cancelled(volatile int32_t* cancel_flag) {
  return g_process_shutting_down.load(std::memory_order_acquire) || load_cancel_flag(cancel_flag) != 0;
}

bool fill_batch_tokens(
    llama_batch_ext* batch,
    const llama_token* tokens,
    int32_t n_tokens,
    llama_pos pos_0,
    bool output_last_logits) {
  if (!batch || !tokens || n_tokens <= 0) return false;
  llama_batch_ext_clear(batch);
  for (int32_t i = 0; i < n_tokens; ++i) {
    const int32_t idx = llama_batch_ext_add_token(batch, 0, tokens[i]);
    const llama_pos pos = pos_0 + i;
    if (idx < 0 || !llama_batch_ext_set_pos(batch, idx, &pos)) return false;
  }
  return !output_last_logits || llama_batch_ext_set_output_logits(batch, n_tokens - 1, true);
}

std::string trim_copy(const std::string& in) {
  size_t start = 0;
  while (start < in.size() && (in[start] == ' ' || in[start] == '\t' || in[start] == '\r' || in[start] == '\n')) {
    ++start;
  }
  size_t end = in.size();
  while (end > start && (in[end - 1] == ' ' || in[end - 1] == '\t' || in[end - 1] == '\r' || in[end - 1] == '\n')) {
    --end;
  }
  return in.substr(start, end - start);
}

}  // namespace

struct pl_llama_handle {
  std::mutex mu;
  llama_model* model = nullptr;
  const llama_vocab* vocab = nullptr;
  llama_context* ctx = nullptr;
  llama_batch_ext* batch = nullptr;
  llama_sampler* sampler = nullptr;
  int32_t n_ctx = 1024;
  std::vector<llama_token> kv_tokens;
  AbortContext abort_ctx;
};

struct AbortCallbackGuard {
  llama_context* ctx;
  AbortContext* abort_ctx;

  AbortCallbackGuard(pl_llama_handle* handle, volatile int32_t* cancel_flag)
      : ctx(handle->ctx), abort_ctx(&handle->abort_ctx) {
    abort_ctx->cancel_flag = cancel_flag;
    llama_set_abort_callback(ctx, abort_callback, abort_ctx);
  }

  ~AbortCallbackGuard() {
    llama_set_abort_callback(ctx, nullptr, nullptr);
    abort_ctx->cancel_flag = nullptr;
  }
};

extern "C" {

pl_llama_handle* pl_llama_init(
    const char* model_path,
    int32_t n_threads,
    int32_t n_ctx,
    char* err_buf,
    int32_t err_buf_len) {
  try {
    if (g_process_shutting_down.load(std::memory_order_acquire)) {
      write_err(err_buf, err_buf_len, "process is shutting down");
      return nullptr;
    }
    if (!model_path || model_path[0] == '\0') {
      write_err(err_buf, err_buf_len, "model_path is empty");
      return nullptr;
    }
    std::call_once(g_backend_once, []() {
      std::atexit(mark_process_shutdown);
      llama_log_set(quiet_llama_log, nullptr);
      llama_backend_init();
    });

#if defined(__ANDROID__)
    const int32_t max_threads = 6;
#else
    const int32_t max_threads = 12;
#endif
    const int32_t threads = std::max<int32_t>(1, std::min<int32_t>(n_threads > 0 ? n_threads : 4, max_threads));
    const int32_t ctx_size = std::max<int32_t>(512, std::min<int32_t>(n_ctx > 0 ? n_ctx : 1024, 2048));

    auto mparams = llama_model_default_params();
    mparams.n_gpu_layers = 0;

    llama_model* model = llama_model_load_from_file(model_path, mparams);
    if (!model) {
      write_err(err_buf, err_buf_len, "llama_model_load_from_file failed");
      return nullptr;
    }

    auto cparams = llama_context_default_params();
    cparams.n_ctx = static_cast<uint32_t>(ctx_size);
    cparams.n_batch = 512;
    cparams.n_ubatch = 256;
    cparams.n_seq_max = 1;
    cparams.n_threads = threads;
    cparams.n_threads_batch = threads;
    cparams.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_AUTO;

    llama_context* ctx = llama_init_from_model(model, cparams);
    if (!ctx) {
      llama_model_free(model);
      write_err(err_buf, err_buf_len, "llama_init_from_model failed");
      return nullptr;
    }

    const llama_vocab* vocab = llama_model_get_vocab(model);
    auto sparams = llama_sampler_chain_default_params();
    llama_sampler* sampler = llama_sampler_chain_init(sparams);
    // Top-K(16) before light repetition penalty (1.05) + deterministic greedy decode keeps sampling O(1) and loop-free.
    llama_sampler_chain_add(sampler, llama_sampler_init_top_k(16));
    llama_sampler_chain_add(sampler, llama_sampler_init_penalties(llama_vocab_n_tokens(vocab), 24, 1.05f, 0.0f, 0.0f));
    llama_sampler_chain_add(sampler, llama_sampler_init_greedy());

    llama_batch_ext* batch = llama_batch_ext_init(ctx);
    if (!batch) {
      llama_sampler_free(sampler);
      llama_free(ctx);
      llama_model_free(model);
      write_err(err_buf, err_buf_len, "llama_batch_ext_init failed");
      return nullptr;
    }

    auto* h = new pl_llama_handle();
    h->model = model;
    h->vocab = vocab;
    h->ctx = ctx;
    h->batch = batch;
    h->sampler = sampler;
    h->n_ctx = ctx_size;
    h->kv_tokens.reserve(static_cast<size_t>(ctx_size));
    return h;
  } catch (...) {
    write_err(err_buf, err_buf_len, "unexpected C++ exception in pl_llama_init");
    return nullptr;
  }
}

int32_t pl_llama_generate_stream(
    pl_llama_handle* handle,
    const char* prompt_utf8,
    int32_t max_tokens,
    volatile int32_t* cancel_flag,
    pl_llama_token_cb token_cb,
    void* user_data,
    char* out_buf,
    int32_t out_buf_len) {
  return pl_llama_generate_stream_ex(handle, prompt_utf8, max_tokens, cancel_flag, token_cb, user_data,
                                     out_buf, out_buf_len, 1, nullptr);
}

int32_t pl_llama_generate_stream_ex(
    pl_llama_handle* handle,
    const char* prompt_utf8,
    int32_t max_tokens,
    volatile int32_t* cancel_flag,
    pl_llama_token_cb token_cb,
    void* user_data,
    char* out_buf,
    int32_t out_buf_len,
    int32_t stop_on_double_newline,
    int32_t* out_finish_reason) {
  if (out_finish_reason) *out_finish_reason = PL_LLAMA_FINISH_ERROR;
  auto cancelled = [&]() {
    if (out_finish_reason) *out_finish_reason = PL_LLAMA_FINISH_CANCELLED;
    return -2;
  };
  try {
    GenerationGuard generation;
    if (out_buf && out_buf_len > 0) out_buf[0] = '\0';
    if (!generation.active) return cancelled();
    if (!handle || !prompt_utf8) return -1;
    if (is_cancelled(cancel_flag)) return cancelled();

    std::lock_guard<std::mutex> lock(handle->mu);
    if (!handle->ctx || !handle->batch || !handle->vocab || !handle->sampler) return -1;
    if (is_cancelled(cancel_flag)) return cancelled();
    const size_t prompt_len = std::strlen(prompt_utf8);
    if (prompt_len == 0) return -1;

    // 1. Tokenize prompt (parse_special=true honors HY-MT1.5 chat tokens verbatim).
    int32_t cap = static_cast<int32_t>(prompt_len) + 32;
    std::vector<llama_token> tokens(static_cast<size_t>(cap));
    int32_t n_tok = llama_tokenize(handle->vocab, prompt_utf8, static_cast<int32_t>(prompt_len), tokens.data(), cap, false, true);
    if (n_tok < 0) {
      cap = -n_tok + 8;
      tokens.resize(static_cast<size_t>(cap));
      n_tok = llama_tokenize(handle->vocab, prompt_utf8, static_cast<int32_t>(prompt_len), tokens.data(), cap, false, true);
    }
    if (n_tok <= 0) return -3;
    tokens.resize(static_cast<size_t>(n_tok));

    const int32_t gen_limit = std::max<int32_t>(8, std::min<int32_t>(max_tokens > 0 ? max_tokens : 128, 384));
    if (n_tok + gen_limit + 4 > handle->n_ctx) {
      // Prompt too long for context: clear KV and fail cleanly rather than crashing.
      llama_memory_clear(llama_get_memory(handle->ctx), true);
      handle->kv_tokens.clear();
      return -4;
    }

    // 2. Reuse longest common KV-cache prefix from previous call to slash prefill latency!
    size_t common = 0;
    const size_t max_common = std::min<size_t>(handle->kv_tokens.size(), tokens.size() > 1 ? tokens.size() - 1 : 0);
    while (common < max_common && handle->kv_tokens[common] == tokens[common]) {
      ++common;
    }
    llama_memory_t mem = llama_get_memory(handle->ctx);
    if (common < handle->kv_tokens.size()) {
      if (!llama_memory_seq_rm(mem, 0, static_cast<llama_pos>(common), -1)) {
        llama_memory_clear(mem, true);
        handle->kv_tokens.clear();
        common = 0;
      } else {
        handle->kv_tokens.resize(common);
      }
    }

    AbortCallbackGuard abort_guard(handle, cancel_flag);
    llama_sampler_reset(handle->sampler);

    // 3. Prefill only the non-cached suffix tokens in bounded micro-batches.
    const int32_t batch_cap = 256;
    for (size_t offset = common; offset < tokens.size(); offset += static_cast<size_t>(batch_cap)) {
      if (is_cancelled(cancel_flag)) return cancelled();
      const int32_t chunk_n = static_cast<int32_t>(std::min<size_t>(static_cast<size_t>(batch_cap), tokens.size() - offset));
      const bool output_last_logits = offset + chunk_n == tokens.size();
      if (!fill_batch_tokens(handle->batch, tokens.data() + offset, chunk_n, static_cast<llama_pos>(offset),
                             output_last_logits) ||
          llama_process(handle->ctx, LLAMA_PROCESS_TYPE_DECODE, handle->batch) != 0) {
        if (is_cancelled(cancel_flag)) {
          // Reset partial aborted KV state cleanly so next call is consistent.
          if (!llama_memory_seq_rm(mem, 0, static_cast<llama_pos>(handle->kv_tokens.size()), -1)) {
            llama_memory_clear(mem, true);
            handle->kv_tokens.clear();
          }
          return cancelled();
        }
        llama_memory_clear(mem, true);
        handle->kv_tokens.clear();
        return -5;
      }
      handle->kv_tokens.insert(handle->kv_tokens.end(), tokens.begin() + static_cast<ptrdiff_t>(offset), tokens.begin() + static_cast<ptrdiff_t>(offset + chunk_n));
    }

    // 4. Autoregressive token decode loop with UTF-8-safe streaming callback.
    std::string full_output;
    std::string pending_utf8;
    full_output.reserve(256);
    char piece_buf[128];
    std::string ready;
    const std::string marker = "<｜hy_";
    auto reason = PL_LLAMA_FINISH_LENGTH;
    auto emit = [&](size_t count) {
      if (count == 0) return;
      full_output.append(ready, 0, count);
      if (token_cb && !is_cancelled(cancel_flag)) {
        token_cb(ready.data(), static_cast<int32_t>(count), user_data);
      }
      ready.erase(0, count);
    };

    for (int32_t step = 0; step < gen_limit; ++step) {
      if (is_cancelled(cancel_flag)) return cancelled();
      const llama_token next_tok = llama_sampler_sample(handle->sampler, handle->ctx, -1);
      llama_sampler_accept(handle->sampler, next_tok);

      if (llama_vocab_is_eog(handle->vocab, next_tok)) {
        reason = PL_LLAMA_FINISH_STOP;
        break;
      }

      int32_t piece_len = llama_token_to_piece(handle->vocab, next_tok, piece_buf, sizeof(piece_buf), 0, true);
      if (piece_len < 0) {
        std::vector<char> big(static_cast<size_t>(-piece_len) + 4);
        piece_len = llama_token_to_piece(handle->vocab, next_tok, big.data(), static_cast<int32_t>(big.size()), 0, true);
        if (piece_len > 0) pending_utf8.append(big.data(), static_cast<size_t>(piece_len));
      } else if (piece_len > 0) {
        pending_utf8.append(piece_buf, static_cast<size_t>(piece_len));
      }

      append_utf8(pending_utf8, ready);
      size_t cut = ready.find(marker);
      if (stop_on_double_newline) {
        const size_t start = full_output.empty() ? 1 : 0;
        cut = std::min(cut, ready.find("\n\n", start));
      }
      if (cut != std::string::npos) {
        emit(cut);
        ready.clear();
        reason = PL_LLAMA_FINISH_STOP;
        break;
      }

      // Retain only a suffix that could still complete a stop sequence.
      size_t count = ready.size();
      const size_t lt = ready.rfind('<');
      if (lt != std::string::npos && marker.compare(0, ready.size() - lt, ready, lt) == 0) {
        count = lt;
      } else if (stop_on_double_newline && count && ready.back() == '\n' && (!full_output.empty() || count > 1)) {
        --count;
      }
      emit(count);

      if (step + 1 < gen_limit) {
        const llama_pos pos = static_cast<llama_pos>(handle->kv_tokens.size());
        if (!fill_batch_tokens(handle->batch, &next_tok, 1, pos, true) ||
            llama_process(handle->ctx, LLAMA_PROCESS_TYPE_DECODE, handle->batch) != 0) {
          if (is_cancelled(cancel_flag)) {
            if (!llama_memory_seq_rm(mem, 0, static_cast<llama_pos>(tokens.size()), -1)) {
              llama_memory_clear(mem, true);
              handle->kv_tokens.clear();
            } else {
              handle->kv_tokens.resize(std::min<size_t>(handle->kv_tokens.size(), tokens.size()));
            }
            return cancelled();
          }
          // Non-cancellation decode error: reset KV state and return error (never return truncated text).
          llama_memory_clear(mem, true);
          handle->kv_tokens.clear();
          return -6;
        }
        handle->kv_tokens.push_back(next_tok);
      }
    }
    emit(ready.size());
    if (is_cancelled(cancel_flag)) return cancelled();

    // Keep only the prompt prefix in KV cache (drop generated output tokens so next sentence
    // reuses the prompt instruction prefix directly!). Clear completely if partial seq_rm fails.
    if (handle->kv_tokens.size() > tokens.size()) {
      if (!llama_memory_seq_rm(mem, 0, static_cast<llama_pos>(tokens.size()), -1)) {
        llama_memory_clear(mem, true);
        handle->kv_tokens.clear();
      } else {
        handle->kv_tokens.resize(tokens.size());
      }
    }

    const std::string final_str = trim_copy(full_output);
    if (!out_buf || out_buf_len <= 0) {
      if (out_finish_reason) *out_finish_reason = reason;
      return static_cast<int32_t>(final_str.size());
    }
    size_t copy_n = std::min<size_t>(final_str.size(), static_cast<size_t>(out_buf_len - 1));
    if (copy_n < final_str.size()) {
      reason = PL_LLAMA_FINISH_BUFFER_CLIPPED;
      // Truncate strictly at a valid UTF-8 codepoint boundary and return exact bytes written.
      copy_n = valid_utf8_prefix_len(final_str.substr(0, copy_n));
    }
    if (copy_n > 0) std::memcpy(out_buf, final_str.data(), copy_n);
    out_buf[copy_n] = '\0';
    if (out_finish_reason) *out_finish_reason = reason;
    return static_cast<int32_t>(copy_n);
  } catch (...) {
    return -99;
  }
}

void pl_llama_reset_cache(pl_llama_handle* handle) {
  if (!handle) return;
  try {
    std::lock_guard<std::mutex> lock(handle->mu);
    if (handle->ctx) {
      llama_memory_clear(llama_get_memory(handle->ctx), true);
    }
    handle->kv_tokens.clear();
  } catch (...) {
  }
}

void pl_llama_set_shutdown(void) {
  std::unique_lock<std::mutex> lock(g_shutdown_mu);
  mark_process_shutdown();
  // A token callback cannot wait for its own generation to finish.
  if (t_in_generation) return;
  g_shutdown_cv.wait(lock, [] { return g_active_generations == 0; });
}

#if defined(_WIN32)
BOOL WINAPI DllMain(HINSTANCE, DWORD reason, LPVOID) {
  if (reason == DLL_PROCESS_DETACH) {
    mark_process_shutdown();
  }
  return TRUE;
}
#endif

void pl_llama_free(pl_llama_handle* handle) {
  if (!handle) return;
  try {
    {
      std::lock_guard<std::mutex> lock(handle->mu);
      if (handle->sampler) {
        llama_sampler_free(handle->sampler);
        handle->sampler = nullptr;
      }
      if (handle->batch) {
        llama_batch_ext_free(handle->batch);
        handle->batch = nullptr;
      }
      if (handle->ctx) {
        llama_free(handle->ctx);
        handle->ctx = nullptr;
      }
      if (handle->model) {
        llama_model_free(handle->model);
        handle->model = nullptr;
      }
      handle->vocab = nullptr;
      handle->kv_tokens.clear();
    }
    delete handle;
  } catch (...) {
  }
}

}  // extern "C"
