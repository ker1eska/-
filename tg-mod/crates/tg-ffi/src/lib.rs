#![allow(clippy::missing_safety_doc)]

use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::ptr;
use std::slice;
use std::sync::Mutex;

use tg_core::archive::AyuEngine;
use tg_core::config::AyuModConfig;

pub struct TgEngine {
    inner: Mutex<AyuEngine>,
}

fn cstr<'a>(p: *const c_char) -> Option<&'a str> {
    if p.is_null() {
        return None;
    }
    unsafe { CStr::from_ptr(p) }.to_str().ok()
}

fn to_cstr(s: &str) -> *mut c_char {
    match CString::new(s) {
        Ok(c) => c.into_raw(),
        Err(_) => CString::new(s.replace('\0', ""))
            .map(|c| c.into_raw())
            .unwrap_or(ptr::null_mut()),
    }
}

fn with_eng<R: Copy, F: FnOnce(&mut AyuEngine) -> R>(engine: *mut TgEngine, default: R, f: F) -> R {
    if engine.is_null() {
        return default;
    }
    catch_unwind(AssertUnwindSafe(|| {
        let eng = unsafe { &*engine };
        let Ok(mut guard) = eng.inner.lock() else {
            return default;
        };
        f(&mut guard)
    }))
    .unwrap_or(default)
}

#[no_mangle]
pub unsafe extern "C" fn tg_init(storage_dir: *const c_char) -> *mut TgEngine {
    catch_unwind(AssertUnwindSafe(|| {
        let Some(dir) = cstr(storage_dir) else {
            return ptr::null_mut();
        };
        match AyuEngine::open(dir) {
            Ok(eng) => Box::into_raw(Box::new(TgEngine {
                inner: Mutex::new(eng),
            })),
            Err(_) => ptr::null_mut(),
        }
    }))
    .unwrap_or(ptr::null_mut())
}

#[no_mangle]
pub unsafe extern "C" fn tg_free(engine: *mut TgEngine) {
    if !engine.is_null() {
        let _ = catch_unwind(AssertUnwindSafe(|| {
            drop(Box::from_raw(engine));
        }));
    }
}

#[no_mangle]
pub unsafe extern "C" fn tg_get_config_json(engine: *mut TgEngine) -> *mut c_char {
    with_eng(engine, ptr::null_mut(), |eng| {
        serde_json::to_string(eng.config())
            .map(|s| to_cstr(&s))
            .unwrap_or(ptr::null_mut())
    })
}

#[no_mangle]
pub unsafe extern "C" fn tg_set_config_json(
    engine: *mut TgEngine,
    config_json: *const c_char,
) -> bool {
    with_eng(engine, false, |eng| {
        let Some(raw) = cstr(config_json) else {
            return false;
        };
        let Ok(cfg) = serde_json::from_str::<AyuModConfig>(raw) else {
            return false;
        };
        eng.set_config(cfg).is_ok()
    })
}

#[no_mangle]
pub unsafe extern "C" fn tg_record_message(
    engine: *mut TgEngine,
    chat_id: i64,
    message_id: i64,
    sender_name: *const c_char,
    is_outgoing: bool,
    timestamp: i64,
    text: *const c_char,
    media_kind: *const c_char,
    was_ttl: bool,
) -> bool {
    with_eng(engine, false, |eng| {
        let sender = cstr(sender_name).unwrap_or("");
        let body = cstr(text).unwrap_or("");
        let kind = cstr(media_kind).unwrap_or("none");
        eng.record_message(
            chat_id,
            message_id,
            sender,
            is_outgoing,
            timestamp,
            body,
            kind,
            was_ttl,
        )
        .is_ok()
    })
}

#[no_mangle]
pub unsafe extern "C" fn tg_record_edit(
    engine: *mut TgEngine,
    chat_id: i64,
    message_id: i64,
    edit_date: i64,
    new_text: *const c_char,
) -> bool {
    with_eng(engine, false, |eng| {
        let text = cstr(new_text).unwrap_or("");
        eng.record_edit(chat_id, message_id, edit_date, text)
            .unwrap_or(false)
    })
}

#[no_mangle]
pub unsafe extern "C" fn tg_mark_deleted(
    engine: *mut TgEngine,
    chat_id: i64,
    message_ids: *const i64,
    count: u64,
    deleted_at: i64,
) -> u32 {
    with_eng(engine, 0, |eng| {
        if message_ids.is_null() || count == 0 {
            return 0;
        }
        let ids = slice::from_raw_parts(message_ids, count as usize);
        eng.mark_deleted(chat_id, ids, deleted_at).unwrap_or(0) as u32
    })
}

#[no_mangle]
pub unsafe extern "C" fn tg_rescue_media_file(
    engine: *mut TgEngine,
    chat_id: i64,
    message_id: i64,
    src_path: *const c_char,
) -> *mut c_char {
    with_eng(engine, ptr::null_mut(), |eng| {
        let Some(src) = cstr(src_path) else {
            return ptr::null_mut();
        };
        match eng.rescue_media_file(chat_id, message_id, src) {
            Ok(Some(dest)) => to_cstr(&dest),
            _ => ptr::null_mut(),
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn tg_chat_archive_json(engine: *mut TgEngine, chat_id: i64) -> *mut c_char {
    with_eng(engine, ptr::null_mut(), |eng| {
        let list = eng.chat_archive(chat_id);
        serde_json::to_string(&list)
            .map(|s| to_cstr(&s))
            .unwrap_or(ptr::null_mut())
    })
}

#[no_mangle]
pub unsafe extern "C" fn tg_all_rescued_json(engine: *mut TgEngine, limit: u32) -> *mut c_char {
    with_eng(engine, ptr::null_mut(), |eng| {
        let list = eng.all_rescued(limit as usize);
        serde_json::to_string(&list)
            .map(|s| to_cstr(&s))
            .unwrap_or(ptr::null_mut())
    })
}

#[no_mangle]
pub unsafe extern "C" fn tg_flush_archive(engine: *mut TgEngine) {
    with_eng(engine, (), |eng| {
        let _ = eng.flush();
    });
}

#[no_mangle]
pub unsafe extern "C" fn tg_clear_archive(engine: *mut TgEngine) {
    with_eng(engine, (), |eng| {
        let _ = eng.clear_archive();
    });
}

#[no_mangle]
pub unsafe extern "C" fn tg_verify_game_pin(engine: *mut TgEngine, pin: *const c_char) -> bool {
    with_eng(engine, false, |eng| {
        let Some(p) = cstr(pin) else {
            return false;
        };
        eng.verify_game_pin(p)
    })
}

#[no_mangle]
pub unsafe extern "C" fn tg_set_game_pin(engine: *mut TgEngine, pin: *const c_char) -> bool {
    with_eng(engine, false, |eng| {
        let Some(p) = cstr(pin) else {
            return false;
        };
        eng.set_game_pin(p).unwrap_or(false)
    })
}

#[no_mangle]
pub unsafe extern "C" fn tg_free_str(ptr: *mut c_char) {
    if !ptr.is_null() {
        let _ = catch_unwind(AssertUnwindSafe(|| {
            drop(CString::from_raw(ptr));
        }));
    }
}
