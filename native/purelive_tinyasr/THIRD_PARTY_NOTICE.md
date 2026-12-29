# Third-Party Notice: purelive_tinyasr

This directory vendors upstream `dkaraush/tinyasr` (v10, commit `c2e03f26`),
licensed under the Apache License, Version 2.0 (see `LICENSE`).

PureLive additions:
- `src/purelive_ffi.rs` and `include/purelive_tinyasr.h`: Panic-safe (`panic = "unwind"` + `catch_unwind`) C ABI exposing direct VAD-free segment decoding (`pl_tinyasr_decode_segment`) and speech-only language identification (`pl_tinylid_predict_speech`) so PureLive reuses its single Silero VAD v6.3 pipeline without double-VAD leading-sentence drops or duplicate VAD assets.
