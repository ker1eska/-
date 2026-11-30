#![allow(clippy::missing_safety_doc)]

use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::Path;
use std::ptr;
use std::sync::Mutex;

use calc_core::calculator::TriggerMode;
use calc_core::vault::{ImportRequest, MediaType};
use calc_core::CalcVaultApp;

struct EngineState {
    app: CalcVaultApp,
    last_error: String,
}

pub struct CvEngine {
    inner: Mutex<EngineState>,
}

fn cstr_to_str<'a>(ptr: *const c_char) -> Option<&'a str> {
    if ptr.is_null() {
        return None;
    }
    unsafe { CStr::from_ptr(ptr) }.to_str().ok()
}

fn to_c_string_ptr(s: &str) -> *mut c_char {
    match CString::new(s) {
        Ok(cs) => cs.into_raw(),
        Err(_) => {
            let clean = s.replace('\0', "");
            CString::new(clean).map(|cs| cs.into_raw()).unwrap_or(ptr::null_mut())
        }
    }
}

fn with_engine<R, F>(engine: *mut CvEngine, default: R, f: F) -> R
where
    R: Copy,
    F: FnOnce(&mut EngineState) -> R,
{
    if engine.is_null() {
        return default;
    }
    let res = catch_unwind(AssertUnwindSafe(|| {
        let eng = unsafe { &*engine };
        let Ok(mut guard) = eng.inner.lock() else {
            return default;
        };
        f(&mut guard)
    }));
    res.unwrap_or(default)
}

#[no_mangle]
pub unsafe extern "C" fn cv_init(storage_dir: *const c_char) -> *mut CvEngine {
    let res = catch_unwind(AssertUnwindSafe(|| {
        let Some(dir) = cstr_to_str(storage_dir) else {
            return ptr::null_mut();
        };
        match CalcVaultApp::open(dir) {
            Ok(app) => Box::into_raw(Box::new(CvEngine {
                inner: Mutex::new(EngineState {
                    app,
                    last_error: String::new(),
                }),
            })),
            Err(_) => ptr::null_mut(),
        }
    }));
    res.unwrap_or(ptr::null_mut())
}

#[no_mangle]
pub unsafe extern "C" fn cv_free(engine: *mut CvEngine) {
    if !engine.is_null() {
        let _ = catch_unwind(AssertUnwindSafe(|| {
            drop(Box::from_raw(engine));
        }));
    }
}

#[no_mangle]
pub unsafe extern "C" fn cv_copy_last_error(engine: *mut CvEngine) -> *mut c_char {
    with_engine(engine, ptr::null_mut(), |st| to_c_string_ptr(&st.last_error))
}

#[no_mangle]
pub unsafe extern "C" fn cv_calc_press(engine: *mut CvEngine, key: *const c_char) -> *mut c_char {
    with_engine(engine, ptr::null_mut(), |st| {
        let Some(k) = cstr_to_str(key) else {
            st.last_error = "null key".into();
            return ptr::null_mut();
        };
        match st.app.press_key(k) {
            Ok(snap) => match serde_json::to_string(&snap) {
                Ok(json) => to_c_string_ptr(&json),
                Err(e) => {
                    st.last_error = e.to_string();
                    ptr::null_mut()
                }
            },
            Err(e) => {
                st.last_error = e.to_string();
                ptr::null_mut()
            }
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn cv_calc_snapshot(engine: *mut CvEngine) -> *mut c_char {
    with_engine(engine, ptr::null_mut(), |st| {
        let snap = st.app.calc_snapshot();
        match serde_json::to_string(&snap) {
            Ok(json) => to_c_string_ptr(&json),
            Err(e) => {
                st.last_error = e.to_string();
                ptr::null_mut()
            }
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn cv_vault_is_unlocked(engine: *mut CvEngine) -> bool {
    with_engine(engine, false, |st| st.app.is_unlocked())
}

#[no_mangle]
pub unsafe extern "C" fn cv_vault_lock(engine: *mut CvEngine) {
    with_engine(engine, (), |st| st.app.lock());
}

#[no_mangle]
pub unsafe extern "C" fn cv_vault_unlock(engine: *mut CvEngine, pin: *const c_char) -> bool {
    with_engine(engine, false, |st| {
        let Some(p) = cstr_to_str(pin) else {
            st.last_error = "null pin".into();
            return false;
        };
        match st.app.unlock_direct(p) {
            Ok(()) => true,
            Err(e) => {
                st.last_error = e.to_string();
                false
            }
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn cv_vault_list_json(engine: *mut CvEngine) -> *mut c_char {
    with_engine(engine, ptr::null_mut(), |st| match st.app.list_index() {
        Ok(idx) => match serde_json::to_string(&idx) {
            Ok(json) => to_c_string_ptr(&json),
            Err(e) => {
                st.last_error = e.to_string();
                ptr::null_mut()
            }
        },
        Err(e) => {
            st.last_error = e.to_string();
            ptr::null_mut()
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn cv_vault_settings_json(engine: *mut CvEngine) -> *mut c_char {
    with_engine(engine, ptr::null_mut(), |st| match st.app.settings() {
        Ok(settings) => match serde_json::to_string(&settings) {
            Ok(json) => to_c_string_ptr(&json),
            Err(e) => {
                st.last_error = e.to_string();
                ptr::null_mut()
            }
        },
        Err(e) => {
            st.last_error = e.to_string();
            ptr::null_mut()
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn cv_vault_import_file(
    engine: *mut CvEngine,
    src_path: *const c_char,
    thumb_path: *const c_char,
    media_type: u8,
    mime: *const c_char,
    original_name: *const c_char,
    width: u32,
    height: u32,
    duration_ms: u64,
    album_id: *const c_char,
) -> *mut c_char {
    with_engine(engine, ptr::null_mut(), |st| {
        let Some(src) = cstr_to_str(src_path) else {
            st.last_error = "null src_path".into();
            return ptr::null_mut();
        };
        let thumb = cstr_to_str(thumb_path).filter(|s| !s.is_empty()).map(Path::new);
        let mime_str = cstr_to_str(mime).unwrap_or("application/octet-stream");
        let name_str = cstr_to_str(original_name).unwrap_or("media");
        let album = cstr_to_str(album_id).filter(|s| !s.is_empty());
        let mt = if media_type == 1 {
            MediaType::Video
        } else {
            MediaType::Photo
        };

        let req = ImportRequest {
            media_type: mt,
            mime: mime_str,
            original_name: name_str,
            width,
            height,
            duration_ms,
            album_id: album,
        };

        match st.app.import_file(src, thumb, req) {
            Ok(item) => match serde_json::to_string(&item) {
                Ok(json) => to_c_string_ptr(&json),
                Err(e) => {
                    st.last_error = e.to_string();
                    ptr::null_mut()
                }
            },
            Err(e) => {
                st.last_error = e.to_string();
                ptr::null_mut()
            }
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn cv_vault_read_blob(
    engine: *mut CvEngine,
    item_id: *const c_char,
    prefer_thumb: bool,
    out_len: *mut u64,
) -> *mut u8 {
    with_engine(engine, ptr::null_mut(), |st| {
        let Some(id) = cstr_to_str(item_id) else {
            st.last_error = "null item_id".into();
            return ptr::null_mut();
        };
        match st.app.read_item_bytes(id, prefer_thumb) {
            Ok(bytes) => {
                let len = bytes.len() as u64;
                if !out_len.is_null() {
                    *out_len = len;
                }
                let mut boxed = bytes.into_boxed_slice();
                let ptr = boxed.as_mut_ptr();
                std::mem::forget(boxed);
                ptr
            }
            Err(e) => {
                if !out_len.is_null() {
                    *out_len = 0;
                }
                st.last_error = e.to_string();
                ptr::null_mut()
            }
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn cv_vault_export_file(
    engine: *mut CvEngine,
    item_id: *const c_char,
    dest_path: *const c_char,
) -> bool {
    with_engine(engine, false, |st| {
        let (Some(id), Some(dest)) = (cstr_to_str(item_id), cstr_to_str(dest_path)) else {
            st.last_error = "invalid arguments".into();
            return false;
        };
        match st.app.export_item_to_path(id, dest) {
            Ok(_) => true,
            Err(e) => {
                st.last_error = e.to_string();
                false
            }
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn cv_vault_delete_item(
    engine: *mut CvEngine,
    item_id: *const c_char,
) -> bool {
    with_engine(engine, false, |st| {
        let Some(id) = cstr_to_str(item_id) else {
            st.last_error = "null item_id".into();
            return false;
        };
        match st.app.delete_item(id) {
            Ok(()) => true,
            Err(e) => {
                st.last_error = e.to_string();
                false
            }
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn cv_vault_create_album(
    engine: *mut CvEngine,
    name: *const c_char,
) -> *mut c_char {
    with_engine(engine, ptr::null_mut(), |st| {
        let Some(n) = cstr_to_str(name) else {
            st.last_error = "null name".into();
            return ptr::null_mut();
        };
        match st.app.create_album(n) {
            Ok(album) => match serde_json::to_string(&album) {
                Ok(json) => to_c_string_ptr(&json),
                Err(e) => {
                    st.last_error = e.to_string();
                    ptr::null_mut()
                }
            },
            Err(e) => {
                st.last_error = e.to_string();
                ptr::null_mut()
            }
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn cv_vault_delete_album(
    engine: *mut CvEngine,
    album_id: *const c_char,
) -> bool {
    with_engine(engine, false, |st| {
        let Some(id) = cstr_to_str(album_id) else {
            st.last_error = "null album_id".into();
            return false;
        };
        match st.app.delete_album(id) {
            Ok(()) => true,
            Err(e) => {
                st.last_error = e.to_string();
                false
            }
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn cv_vault_move_item(
    engine: *mut CvEngine,
    item_id: *const c_char,
    album_id: *const c_char,
) -> bool {
    with_engine(engine, false, |st| {
        let Some(id) = cstr_to_str(item_id) else {
            st.last_error = "null item_id".into();
            return false;
        };
        let alb = cstr_to_str(album_id).filter(|s| !s.is_empty());
        match st.app.move_item_to_album(id, alb) {
            Ok(()) => true,
            Err(e) => {
                st.last_error = e.to_string();
                false
            }
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn cv_vault_toggle_favorite(
    engine: *mut CvEngine,
    item_id: *const c_char,
) -> i32 {
    with_engine(engine, -1, |st| {
        let Some(id) = cstr_to_str(item_id) else {
            st.last_error = "null item_id".into();
            return -1;
        };
        match st.app.toggle_favorite(id) {
            Ok(fav) => i32::from(fav),
            Err(e) => {
                st.last_error = e.to_string();
                -1
            }
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn cv_vault_get_stream_url(
    engine: *mut CvEngine,
    item_id: *const c_char,
) -> *mut c_char {
    with_engine(engine, ptr::null_mut(), |st| {
        let Some(id) = cstr_to_str(item_id) else {
            st.last_error = "null item_id".into();
            return ptr::null_mut();
        };
        match st.app.stream_url(id) {
            Ok(url) => to_c_string_ptr(&url),
            Err(e) => {
                st.last_error = e.to_string();
                ptr::null_mut()
            }
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn cv_vault_change_pin(
    engine: *mut CvEngine,
    old_pin: *const c_char,
    new_pin: *const c_char,
) -> bool {
    with_engine(engine, false, |st| {
        let (Some(old), Some(new)) = (cstr_to_str(old_pin), cstr_to_str(new_pin)) else {
            st.last_error = "null pin".into();
            return false;
        };
        match st.app.change_pin(old, new) {
            Ok(()) => true,
            Err(e) => {
                st.last_error = e.to_string();
                false
            }
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn cv_vault_set_trigger_mode(engine: *mut CvEngine, mode: u8) -> bool {
    with_engine(engine, false, |st| {
        match st.app.set_trigger_mode(TriggerMode::from_u8(mode)) {
            Ok(()) => true,
            Err(e) => {
                st.last_error = e.to_string();
                false
            }
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn cv_free_str(ptr: *mut c_char) {
    if !ptr.is_null() {
        let _ = catch_unwind(AssertUnwindSafe(|| {
            drop(CString::from_raw(ptr));
        }));
    }
}

#[no_mangle]
pub unsafe extern "C" fn cv_free_bytes(ptr: *mut u8, len: u64) {
    if !ptr.is_null() {
        let _ = catch_unwind(AssertUnwindSafe(|| {
            let slice = std::ptr::slice_from_raw_parts_mut(ptr, len as usize);
            drop(Box::from_raw(slice));
        }));
    }
}
