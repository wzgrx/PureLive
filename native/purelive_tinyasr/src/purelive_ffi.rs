//! Pointer validity, buffer sizes and handle lifetimes follow purelive_tinyasr.h.
#![allow(unsafe_code)]

use alloc::sync::Arc;
use std::ffi::{CStr, c_char};
use std::fmt::Write;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::Path;
use std::ptr::{self, null_mut};
use std::sync::Mutex;

use crate::context::ContextGraph;
use crate::text::{balance_quotes, cap, end_mark, is_end, show_quotes, trim_trail, units, words};
use crate::{lid, model, par};

const PL_TINYASR_ABI_VERSION: u32 = 1;
const MAX_SAMPLES: usize = 30 * 16_000;

pub struct PlTinyAsrModel {
    asr: model::Model,
    exec: Option<Arc<par::Exec>>,
    cache: Mutex<Option<CachedContext>>,
}

struct CachedContext {
    lang_idx: usize,
    phrases_text: String,
    score_bits: u32,
    graph: Option<Arc<ContextGraph>>,
}

pub struct PlTinyLidModel(lid::Model);

impl PlTinyAsrModel {
    fn context(&self, lang_idx: usize, text: &str, score: f32) -> Option<Arc<ContextGraph>> {
        if text.is_empty() {
            return None;
        }
        let score = if score.is_finite() && score > 0.0 { score } else { crate::DEFAULT_CONTEXT_SCORE };
        let score_bits = score.to_bits();
        let mut cache = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(c) = cache.as_ref() {
            if c.lang_idx == lang_idx && c.score_bits == score_bits && c.phrases_text == text {
                return c.graph.clone();
            }
        }
        let phrases: Vec<_> = text.split(['\n', '\r']).map(str::trim).filter(|s| !s.is_empty()).collect();
        let graph = self.asr.build_context_phrases(lang_idx, &phrases, score).map(Arc::new);
        *cache = Some(CachedContext { lang_idx, phrases_text: text.into(), score_bits, graph: graph.clone() });
        graph
    }

    fn decode(&self, pcm: &[f32], idx: usize, beam: u32, ctx: Option<&ContextGraph>, punct: bool) -> String {
        let tk = par::enter(self.exec.as_ref(), || {
            self.asr.full(pcm, idx, beam.clamp(1, 8) as usize, false, ctx)
        });
        crate::pool::clear();
        let info = &self.asr.langs[idx];
        let mut ws = words(&self.asr.pieces, &tk, 0.0);
        if ws.is_empty() {
            return String::new();
        }
        ws[0].w = cap(&ws[0].w);
        let last = ws.last_mut().unwrap();
        let ends_cjk = last.w.chars().next_back().is_some_and(|c| matches!(c, '。' | '！' | '？' | '…'));
        if punct && !ends_cjk && !is_end(&last.w, info) {
            last.w = crate::compat::cat_char(trim_trail(&last.w, info), end_mark(info));
        }
        let mut text = String::new();
        for (i, w) in units(balance_quotes(ws), info.units).into_iter().enumerate() {
            if i > 0 && !w.join {
                text.push(' ');
            }
            text.push_str(&show_quotes(w.w, info));
        }
        text
    }
}

unsafe fn string<'a>(p: *const c_char) -> Result<&'a str, String> {
    if p.is_null() {
        return Err("null string".into());
    }
    unsafe { CStr::from_ptr(p) }.to_str().map_err(|_| "invalid UTF-8".into())
}

unsafe fn write_text(buf: *mut c_char, capacity: usize, text: &str) -> i32 {
    if buf.is_null() || capacity == 0 {
        return 0;
    }
    let mut n = text.len().min(capacity - 1).min(i32::MAX as usize);
    while !text.is_char_boundary(n) {
        n -= 1;
    }
    unsafe {
        ptr::copy(text.as_ptr(), buf.cast(), n);
        *buf.add(n) = 0;
    }
    n as i32
}

unsafe fn clean_pcm(p: *const f32, n: usize) -> Result<Vec<f32>, String> {
    if p.is_null() || n == 0 {
        return Err("missing speech PCM".into());
    }
    let samples = unsafe { std::slice::from_raw_parts(p, n.min(MAX_SAMPLES)) };
    Ok(samples.iter().map(|&v| if v.is_finite() { v.clamp(-1.0, 1.0) } else { 0.0 }).collect())
}

// Keep error formatting inside the same unwind boundary as inference and loading.
unsafe fn guarded<T>(err: *mut c_char, capacity: usize, failure: T, panic: T, f: impl FnOnce() -> Result<T, String>) -> T {
    catch_unwind(AssertUnwindSafe(|| {
        unsafe { write_text(err, capacity, "") };
        f().unwrap_or_else(|message| {
            unsafe { write_text(err, capacity, &message) };
            failure
        })
    })).unwrap_or_else(|_| {
        unsafe { write_text(err, capacity, "Rust panic") };
        panic
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn pl_tinyasr_abi_version() -> u32 {
    catch_unwind(AssertUnwindSafe(|| PL_TINYASR_ABI_VERSION)).unwrap_or(0)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn pl_tinyasr_engine_version() -> u32 {
    catch_unwind(AssertUnwindSafe(|| crate::version())).unwrap_or(0)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn pl_tinyasr_model_load(
    tzf_path: *const c_char, threads: u32, err_buf: *mut c_char, err_cap: usize,
) -> *mut PlTinyAsrModel {
    unsafe {
        guarded(err_buf, err_cap, null_mut(), null_mut(), || {
            let asr = model::Model::from_file(Path::new(string(tzf_path)?))?;
            let exec = (threads > 1).then(|| Arc::new(par::Exec::Pool(par::Pool::new(threads.min(8) as usize))));
            Ok(Box::into_raw(Box::new(PlTinyAsrModel { asr, exec, cache: Mutex::new(None) })))
        })
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn pl_tinyasr_model_free(model: *mut PlTinyAsrModel) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if !model.is_null() {
            drop(unsafe { Box::from_raw(model) });
        }
    }));
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn pl_tinyasr_model_lang_count(model: *const PlTinyAsrModel) -> usize {
    catch_unwind(AssertUnwindSafe(|| unsafe { model.as_ref() }.map_or(0, |m| m.asr.langs.len()))).unwrap_or(0)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn pl_tinyasr_model_lang_code(
    model: *const PlTinyAsrModel, index: usize, out_buf: *mut c_char, out_cap: usize,
) -> i32 {
    catch_unwind(AssertUnwindSafe(|| unsafe {
        if out_buf.is_null() || out_cap == 0 {
            return -1;
        }
        match model.as_ref().and_then(|m| m.asr.langs.get(index)) {
            Some(lang) => write_text(out_buf, out_cap, &lang.code),
            None => -1,
        }
    })).unwrap_or(-2)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn pl_tinyasr_decode_segment(
    model: *const PlTinyAsrModel, lang: *const c_char, pcm: *const f32, n_samples: usize, beam: u32,
    phrases_newline_sep: *const c_char, context_score: f32, final_punct: u8,
    out_buf: *mut c_char, out_cap: usize, err_buf: *mut c_char, err_cap: usize,
) -> i32 {
    unsafe {
        guarded(err_buf, err_cap, -1, -2, || {
            let m = model.as_ref().ok_or("null ASR model")?;
            let codes: Vec<_> = m.asr.langs.iter().map(|l| l.code.as_str()).collect();
            let idx = crate::one_lang(&codes, string(lang)?)?;
            if out_buf.is_null() || out_cap == 0 {
                return Err("missing output buffer".into());
            }
            if n_samples == 0 {
                return Ok(write_text(out_buf, out_cap, ""));
            }
            let audio = clean_pcm(pcm, n_samples)?;
            let ctx = if phrases_newline_sep.is_null() {
                None
            } else {
                m.context(idx, string(phrases_newline_sep)?, context_score)
            };
            let text = m.decode(&audio, idx, beam, ctx.as_deref(), final_punct != 0);
            Ok(write_text(out_buf, out_cap, &text))
        })
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn pl_tinylid_load_file(
    lid_path: *const c_char, threads: u32, err_buf: *mut c_char, err_cap: usize,
) -> *mut PlTinyLidModel {
    unsafe {
        guarded(err_buf, err_cap, null_mut(), null_mut(), || {
            let bytes = std::fs::read(string(lid_path)?).map_err(|e| e.to_string())?;
            let mut lid = lid::Model::from_bytes(&bytes)?;
            lid.set_threads(threads.min(8) as usize);
            Ok(Box::into_raw(Box::new(PlTinyLidModel(lid))))
        })
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn pl_tinylid_free(model: *mut PlTinyLidModel) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if !model.is_null() {
            drop(unsafe { Box::from_raw(model) });
        }
    }));
}

fn json_escape(s: &str) -> String {
    let mut out = String::new();
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\0'..='\u{1f}' => write!(out, "\\u{:04x}", c as u32).unwrap(),
            _ => out.push(c),
        }
    }
    out
}

fn prediction_json(top: &[(&str, f32)]) -> String {
    let fields = |(lang, p): (&str, f32)| {
        let prob = if p.is_finite() { p } else { 0.0 };
        format!(r#""lang":"{}","prob":{prob:.4}"#, json_escape(lang))
    };
    let first = fields(top.first().copied().unwrap_or(("other", 0.0)));
    let mut out = format!(r#"{{{first},"top":["#);
    for (i, &entry) in top.iter().enumerate() {
        if i > 0 {
            out.push(',');
        }
        write!(out, "{{{}}}", fields(entry)).unwrap();
    }
    out.push_str("]}");
    out
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn pl_tinylid_predict_speech(
    model: *const PlTinyLidModel, speech_pcm: *const f32, n_samples: usize,
    candidates_csv: *const c_char, exact_mode: u8, out_json_buf: *mut c_char, out_json_cap: usize,
    err_buf: *mut c_char, err_cap: usize,
) -> i32 {
    unsafe {
        guarded(err_buf, err_cap, -1, -2, || {
            let m = &model.as_ref().ok_or("null LID model")?.0;
            if out_json_buf.is_null() || out_json_cap == 0 {
                return Err("missing JSON buffer".into());
            }
            write_text(out_json_buf, out_json_cap, "");
            let audio = clean_pcm(speech_pcm, n_samples)?;
            let csv = if candidates_csv.is_null() { "" } else { string(candidates_csv)? };
            let mode = if exact_mode != 0 { lid::Mode::Exact } else { lid::Mode::Fast };
            let mut probs = m.predict_parallel(&audio, mode);
            if !csv.is_empty() {
                let cands: Vec<_> = csv.split(',').map(str::trim).filter(|s| !s.is_empty()).collect();
                probs = m.restrict(&probs, &cands);
            }
            let json = prediction_json(&m.top(&probs, 5));
            if json.len() >= out_json_cap {
                return Err("JSON buffer too small".into());
            }
            Ok(write_text(out_json_buf, out_json_cap, &json))
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ptr::null;

    #[test]
    fn versions_and_null_handles() {
        unsafe {
            assert_eq!(pl_tinyasr_abi_version(), 1);
            assert_eq!(pl_tinyasr_engine_version(), 10);
            pl_tinyasr_model_free(null_mut());
            pl_tinylid_free(null_mut());
            assert_eq!(pl_tinyasr_model_lang_count(null()), 0);
            assert_eq!(pl_tinyasr_model_lang_code(null(), 0, null_mut(), 0), -1);
            let mut err = [0; 64];
            let e = err.as_mut_ptr();
            assert!(pl_tinyasr_model_load(null(), 1, e, 64).is_null());
            assert_ne!(err[0], 0);
            err.fill(0);
            assert!(pl_tinylid_load_file(null(), 1, e, 64).is_null());
            assert_ne!(err[0], 0);
            err.fill(0);
            let rc = pl_tinyasr_decode_segment(null(), null(), null(), 0, 1, null(), 0., 0, null_mut(), 0, e, 64);
            assert_eq!(rc, -1);
            assert_ne!(err[0], 0);
            err.fill(0);
            assert_eq!(pl_tinylid_predict_speech(null(), null(), 0, null(), 0, null_mut(), 0, e, 64), -1);
            assert_ne!(err[0], 0);
        }
    }

    #[test]
    fn missing_files_and_utf8() {
        unsafe {
            let path = c"/missing/不存在.tzf".as_ptr();
            let mut err = [1; 6];
            let e = err.as_mut_ptr();
            assert!(pl_tinyasr_model_load(path, 2, e, 5).is_null());
            assert!((1..=4).contains(&string(e).unwrap().len()));
            err.fill(1);
            assert!(pl_tinylid_load_file(path, 2, e, 5).is_null());
            assert!((1..=4).contains(&string(e).unwrap().len()));
            assert_eq!(write_text(e, 5, "日本"), 3);
            assert_eq!(string(e).unwrap(), "日");
            assert_eq!(err[5], 1);
            assert_eq!(guarded(e, 5, -1, -2, || panic!("test")), -2);
        }
    }

    #[test]
    fn sanitize_and_escape() {
        let pcm = [f32::NAN, f32::INFINITY, f32::NEG_INFINITY, -3., 2., 0.5];
        assert_eq!(unsafe { clean_pcm(pcm.as_ptr(), pcm.len()) }.unwrap(), [0., 0., 0., -1., 1., 0.5]);
        assert_eq!(json_escape("日\"\\\n\0"), r#"日\"\\\u000a\u0000"#);
        assert_eq!(prediction_json(&[("ja", 0.5)]),
            r#"{"lang":"ja","prob":0.5000,"top":[{"lang":"ja","prob":0.5000}]}"#);
    }

    #[test]
    fn local_models() {
        let ja = c"/tmp/tinyasr_bench/models/tinyasr_raw/ja.tzf";
        let lid = c"/tmp/tinyasr_bench/models/tinyasr_raw/tinylid.bin";
        if ![ja, lid].iter().all(|p| Path::new(p.to_str().unwrap()).is_file()) {
            return;
        }
        unsafe {
            let mut err = [0; 256];
            let mut out = [0; 512];
            let (e, o) = (err.as_mut_ptr(), out.as_mut_ptr());
            let pcm = [0.0; 3200];
            let m = pl_tinyasr_model_load(ja.as_ptr(), 2, e, 256);
            assert!(!m.is_null(), "{:?}", string(e));
            assert!(pl_tinyasr_model_lang_count(m) > 0);
            assert_eq!(pl_tinyasr_model_lang_code(m, 0, o, 512), 2);
            assert_eq!(string(o).unwrap(), "ja");
            let decode = |p, n| pl_tinyasr_decode_segment(m, c"ja".as_ptr(), p, n, 1,
                c" 東京\r\n".as_ptr(), 0., 1, o, 512, e, 256);
            assert_eq!(decode(null(), 0), 0);
            assert_eq!(out[0], 0);
            assert_eq!(decode(null(), 1), -1);
            assert!(decode(pcm.as_ptr(), pcm.len()) >= 0, "{:?}", string(e));
            pl_tinyasr_model_free(m);
            let l = pl_tinylid_load_file(lid.as_ptr(), 2, e, 256);
            assert!(!l.is_null(), "{:?}", string(e));
            let predict = |p, n| pl_tinylid_predict_speech(l, p, n, c"ja, en".as_ptr(), 0, o, 512, e, 256);
            assert_eq!(predict(null(), 1), -1);
            assert_eq!(predict(pcm.as_ptr(), 0), -1);
            assert!(predict(pcm.as_ptr(), pcm.len()) > 0, "{:?}", string(e));
            assert!(string(o).unwrap().ends_with("]}"));
            pl_tinylid_free(l);
        }
    }
}
