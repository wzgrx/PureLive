#include "purelive_llama.h"

#include "llama.h"

#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

namespace {

std::once_flag g_backend_once;

void quiet_llama_log(enum ggml_log_level level, const char* text, void* user_data) {
  (void)level;
  (void)text;
  (void)user_data;
}

void write_err(char* buf, int32_t len, const char* msg) {
  if (!buf || len <= 0 || !msg) return;
  std::snprintf(buf, static_cast<size_t>(len), "%s", msg);
}

// Returns the longest valid UTF-8 prefix length (in bytes) of s so split multi-byte
// CJK sequences are never flushed mid-character to Dart callbacks.
size_t valid_utf8_prefix_len(const std::string& s) {
  const size_t n = s.size();
  size_t i = 0;
  while (i < n) {
    const unsigned char c = static_cast<unsigned char>(s[i]);
    size_t seq = 1;
    if ((c & 0x80u) == 0x00u) {
      seq = 1;
    } else if ((c & 0xE0u) == 0xC0u) {
      seq = 2;
    } else if ((c & 0xF0u) == 0xE0u) {
      seq = 3;
    } else if ((c & 0xF8u) == 0xF0u) {
      seq = 4;
    } else {
      // Stray invalid byte: advance 1 byte rather than wedging the buffer.
      i += 1;
      continue;
    }
    if (i + seq > n) break;
    i += seq;
  }
  return i;
}

struct AbortContext {
  volatile int32_t* cancel_flag = nullptr;
};

bool abort_callback(void* data) {
  if (!data) return false;
  auto* ctx = static_cast<AbortContext*>(data);
  if (!ctx->cancel_flag) return false;
  return __atomic_load_n(ctx->cancel_flag, __ATOMIC_RELAXED) != 0;
}

bool is_cancelled(volatile int32_t* cancel_flag) {
  if (!cancel_flag) return false;
  return __atomic_load_n(cancel_flag, __ATOMIC_RELAXED) != 0;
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
  llama_sampler* sampler = nullptr;
  int32_t n_ctx = 1024;
  std::vector<llama_token> kv_tokens;
  AbortContext abort_ctx;
};

extern "C" {

pl_llama_handle* pl_llama_init(
    const char* model_path,
    int32_t n_threads,
    int32_t n_ctx,
    char* err_buf,
    int32_t err_buf_len) {
  try {
    if (!model_path || model_path[0] == '\0') {
      write_err(err_buf, err_buf_len, "model_path is empty");
      return nullptr;
    }
    std::call_once(g_backend_once, []() {
      llama_log_set(quiet_llama_log, nullptr);
      llama_backend_init();
    });

    const int32_t threads = std::max<int32_t>(1, std::min<int32_t>(n_threads > 0 ? n_threads : 4, 6));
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

    auto* h = new pl_llama_handle();
    h->model = model;
    h->vocab = vocab;
    h->ctx = ctx;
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
  try {
    if (!handle || !handle->ctx || !handle->vocab || !prompt_utf8) return -1;
    if (out_buf && out_buf_len > 0) out_buf[0] = '\0';
    if (is_cancelled(cancel_flag)) return -2;

    std::lock_guard<std::mutex> lock(handle->mu);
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

    handle->abort_ctx.cancel_flag = cancel_flag;
    llama_set_abort_callback(handle->ctx, abort_callback, &handle->abort_ctx);
    llama_sampler_reset(handle->sampler);

    // 3. Prefill only the non-cached suffix tokens in bounded micro-batches.
    const int32_t batch_cap = 256;
    for (size_t offset = common; offset < tokens.size(); offset += static_cast<size_t>(batch_cap)) {
      if (is_cancelled(cancel_flag)) {
        llama_set_abort_callback(handle->ctx, nullptr, nullptr);
        return -2;
      }
      const int32_t chunk_n = static_cast<int32_t>(std::min<size_t>(static_cast<size_t>(batch_cap), tokens.size() - offset));
      llama_batch batch = llama_batch_get_one(tokens.data() + offset, chunk_n);
      const int32_t rc = llama_decode(handle->ctx, batch);
      if (rc != 0) {
        llama_set_abort_callback(handle->ctx, nullptr, nullptr);
        if (is_cancelled(cancel_flag)) {
          // Reset partial aborted KV state cleanly so next call is consistent.
          if (!llama_memory_seq_rm(mem, 0, static_cast<llama_pos>(handle->kv_tokens.size()), -1)) {
            llama_memory_clear(mem, true);
            handle->kv_tokens.clear();
          }
          return -2;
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

    for (int32_t step = 0; step < gen_limit; ++step) {
      if (is_cancelled(cancel_flag)) {
        llama_set_abort_callback(handle->ctx, nullptr, nullptr);
        return -2;
      }
      const llama_token next_tok = llama_sampler_sample(handle->sampler, handle->ctx, -1);
      llama_sampler_accept(handle->sampler, next_tok);

      if (llama_vocab_is_eog(handle->vocab, next_tok)) break;

      int32_t piece_len = llama_token_to_piece(handle->vocab, next_tok, piece_buf, sizeof(piece_buf), 0, true);
      if (piece_len < 0) {
        std::vector<char> big(static_cast<size_t>(-piece_len) + 4);
        piece_len = llama_token_to_piece(handle->vocab, next_tok, big.data(), static_cast<int32_t>(big.size()), 0, true);
        if (piece_len > 0) pending_utf8.append(big.data(), static_cast<size_t>(piece_len));
      } else if (piece_len > 0) {
        pending_utf8.append(piece_buf, static_cast<size_t>(piece_len));
      }

      // Stop if model begins emitting a special HY-MT turn marker.
      if (pending_utf8.find("<｜hy_") != std::string::npos) {
        const size_t cut = pending_utf8.find("<｜hy_");
        pending_utf8.resize(cut);
        if (!pending_utf8.empty()) {
          full_output.append(pending_utf8);
          if (token_cb) token_cb(pending_utf8.data(), static_cast<int32_t>(pending_utf8.size()), user_data);
          pending_utf8.clear();
        }
        break;
      }

      const size_t flush_len = valid_utf8_prefix_len(pending_utf8);
      if (flush_len > 0) {
        std::string ready = pending_utf8.substr(0, flush_len);
        pending_utf8.erase(0, flush_len);
        full_output.append(ready);
        if (token_cb) {
          token_cb(ready.data(), static_cast<int32_t>(ready.size()), user_data);
        }
        // Stop cleanly on double-newline once we already have non-empty translation output.
        if (full_output.size() >= 2 && full_output.find("\n\n") != std::string::npos) {
          full_output.resize(full_output.find("\n\n"));
          break;
        }
      }

      if (step + 1 < gen_limit) {
        llama_token tok_arr[1] = {next_tok};
        llama_batch next_batch = llama_batch_get_one(tok_arr, 1);
        const int32_t rc = llama_decode(handle->ctx, next_batch);
        if (rc != 0) {
          llama_set_abort_callback(handle->ctx, nullptr, nullptr);
          if (is_cancelled(cancel_flag)) {
            if (!llama_memory_seq_rm(mem, 0, static_cast<llama_pos>(tokens.size()), -1)) {
              llama_memory_clear(mem, true);
              handle->kv_tokens.clear();
            } else {
              handle->kv_tokens.resize(std::min<size_t>(handle->kv_tokens.size(), tokens.size()));
            }
            return -2;
          }
          // Non-cancellation decode error: reset KV state and return error (never return truncated text).
          llama_memory_clear(mem, true);
          handle->kv_tokens.clear();
          return -6;
        }
        handle->kv_tokens.push_back(next_tok);
      }
    }

    llama_set_abort_callback(handle->ctx, nullptr, nullptr);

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
      return static_cast<int32_t>(final_str.size());
    }
    size_t copy_n = std::min<size_t>(final_str.size(), static_cast<size_t>(out_buf_len - 1));
    if (copy_n < final_str.size()) {
      // Truncate strictly at a valid UTF-8 codepoint boundary and return exact bytes written.
      copy_n = valid_utf8_prefix_len(final_str.substr(0, copy_n));
    }
    if (copy_n > 0) std::memcpy(out_buf, final_str.data(), copy_n);
    out_buf[copy_n] = '\0';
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

void pl_llama_free(pl_llama_handle* handle) {
  if (!handle) return;
  try {
    {
      std::lock_guard<std::mutex> lock(handle->mu);
      if (handle->sampler) {
        llama_sampler_free(handle->sampler);
        handle->sampler = nullptr;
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
