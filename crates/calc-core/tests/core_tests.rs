use std::fs;
use std::io::{Read, Write};
use std::net::TcpStream;
use std::path::PathBuf;

use calc_core::calculator::TriggerMode;
use calc_core::vault::{ImportRequest, MediaType};
use calc_core::CalcVaultApp;

fn temp_vault_dir(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("calc_vault_test_{}_{}", name, std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    dir
}

fn press_seq(app: &mut CalcVaultApp, keys: &[&str]) -> calc_core::calculator::CalcSnapshot {
    let mut last = app.calc_snapshot();
    for k in keys {
        last = app.press_key(k).unwrap();
    }
    last
}

#[test]
fn calculator_apple_math_and_pin_isolation() {
    let dir = temp_vault_dir("math");
    let mut app = CalcVaultApp::open(&dir).unwrap();

    // 0.1 + 0.2 = 0.3
    let snap = press_seq(&mut app, &["0", ".", "1", "+", "0", ".", "2", "="]);
    assert_eq!(snap.display, "0.3");
    assert!(!snap.unlocked);

    // Repeat '=' adds 0.2 again -> 0.5
    let snap = app.press_key("=").unwrap();
    assert_eq!(snap.display, "0.5");

    // 100 + 10 % = -> 110
    press_seq(&mut app, &["AC", "1", "0", "0", "+", "1", "0", "%"]);
    assert_eq!(app.calc_snapshot().display, "10");
    let snap = app.press_key("=").unwrap();
    assert_eq!(snap.display, "110");

    // 2 + * 3 = -> 6 (operator replacement)
    let snap = press_seq(&mut app, &["AC", "2", "+", "*", "3", "="]);
    assert_eq!(snap.display, "6");

    // Arithmetic resulting in 210910 must NOT unlock
    let snap = press_seq(
        &mut app,
        &["AC", "2", "1", "0", "9", "0", "0", "+", "1", "0", "="],
    );
    assert_eq!(snap.display, "210,910");
    assert!(!snap.unlocked);
    assert!(!app.is_unlocked());

    // Wrong 6-digit number does NOT unlock and stays on display
    let snap = press_seq(&mut app, &["AC", "1", "2", "3", "4", "5", "6"]);
    assert_eq!(snap.display, "123,456");
    assert!(!snap.unlocked);

    // Division by zero -> Error
    let snap = press_seq(&mut app, &["AC", "5", "/", "0", "="]);
    assert_eq!(snap.display, "Error");
    assert!(snap.is_error);

    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn secret_pin_210910_immediate_and_on_equals_modes() {
    let dir = temp_vault_dir("pin_modes");
    let mut app = CalcVaultApp::open(&dir).unwrap();

    // Fresh typing of 210910 unlocks immediately and resets calculator display to 0
    let snap = press_seq(&mut app, &["2", "1", "0", "9", "1", "0"]);
    assert!(snap.unlocked);
    assert_eq!(snap.display, "0");
    assert!(app.is_unlocked());

    // Switch to OnEquals mode and change PIN to 9876
    app.set_trigger_mode(TriggerMode::OnEquals).unwrap();
    app.change_pin("210910", "9876").unwrap();
    app.lock();
    assert!(!app.is_unlocked());

    // Typing 9876 without '=' should NOT unlock yet
    let snap = press_seq(&mut app, &["9", "8", "7", "6"]);
    assert!(!snap.unlocked);
    assert_eq!(snap.display, "9,876");

    // Pressing '=' unlocks now
    let snap = app.press_key("=").unwrap();
    assert!(snap.unlocked);
    assert!(app.is_unlocked());

    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn encrypted_vault_and_range_streaming() {
    let dir = temp_vault_dir("vault_stream");
    let mut app = CalcVaultApp::open(&dir).unwrap();
    app.unlock_direct("210910").unwrap();

    // Create a 200 KiB synthetic video payload spanning multiple 64 KiB AEAD chunks
    let mut payload = vec![0u8; 200 * 1024 + 123];
    for (i, b) in payload.iter_mut().enumerate() {
        *b = ((i * 31 + 7) % 251) as u8;
    }

    let item = app
        .import_bytes(
            &payload,
            ImportRequest {
                media_type: MediaType::Video,
                mime: "video/mp4",
                original_name: "secret_clip.mp4",
                width: 1920,
                height: 1080,
                duration_ms: 4200,
                album_id: None,
            },
        )
        .unwrap();

    // Plaintext filename and raw payload must not appear on disk in cleartext
    let blob_disk = fs::read(dir.join(&item.blob_name)).unwrap();
    assert!(!blob_disk.windows(32).any(|w| w == &payload[..32]));
    assert!(!dir.join("secret_clip.mp4").exists());

    // Verify byte-range HTTP streaming across chunk boundaries (offset 65000..70000)
    let url = app.stream_url(&item.id).unwrap();
    let without_scheme = url.strip_prefix("http://").unwrap();
    let (host_port, path_query) = without_scheme.split_once('/').unwrap();

    let mut conn = TcpStream::connect(host_port).unwrap();
    let req = format!(
        "GET /{} HTTP/1.1\r\nHost: {}\r\nRange: bytes=65000-70999\r\nConnection: close\r\n\r\n",
        path_query, host_port
    );
    conn.write_all(req.as_bytes()).unwrap();
    let mut resp = Vec::new();
    conn.read_to_end(&mut resp).unwrap();

    let hdr_end = resp.windows(4).position(|w| w == b"\r\n\r\n").unwrap();
    let hdr_str = std::str::from_utf8(&resp[..hdr_end]).unwrap();
    assert!(hdr_str.starts_with("HTTP/1.1 206 Partial Content"));
    assert!(hdr_str.contains("Content-Range: bytes 65000-70999/204923"));
    let body = &resp[hdr_end + 4..];
    assert_eq!(body, &payload[65000..71000]);

    // Lock vault -> existing stream URL must immediately return 403 Forbidden
    app.lock();
    let mut conn2 = TcpStream::connect(host_port).unwrap();
    conn2.write_all(req.as_bytes()).unwrap();
    let mut resp2 = String::new();
    conn2.read_to_string(&mut resp2).unwrap();
    assert!(resp2.starts_with("HTTP/1.1 403 Forbidden"));

    let _ = fs::remove_dir_all(&dir);
}
