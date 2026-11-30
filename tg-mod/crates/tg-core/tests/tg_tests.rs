use std::fs;
use std::path::PathBuf;

use tg_core::archive::AyuEngine;

fn temp_dir(name: &str) -> PathBuf {
    let p = std::env::temp_dir().join(format!("ayu_tg_test_{}_{}", name, std::process::id()));
    let _ = fs::remove_dir_all(&p);
    fs::create_dir_all(&p).unwrap();
    p
}

#[test]
fn anti_delete_edit_history_and_ttl_rescue() {
    let dir = temp_dir("archive");
    let src_media = dir.join("secret_photo.jpg");
    fs::write(&src_media, b"fake_jpeg_payload_12345").unwrap();

    {
        let mut eng = AyuEngine::open(&dir).unwrap();
        eng.record_message(1001, 10, "Alice", false, 1700000100, "initial secret", "photo", true)
            .unwrap();
        let saved = eng.rescue_media_file(1001, 10, &src_media).unwrap().unwrap();
        assert!(PathBuf::from(&saved).exists());

        // Simulate original cache deletion by TDLib
        fs::remove_file(&src_media).unwrap();
        assert!(PathBuf::from(&saved).exists());

        // Simulate two edits
        assert!(eng.record_edit(1001, 10, 1700000120, "edited once").unwrap());
        assert!(eng.record_edit(1001, 10, 1700000140, "edited twice").unwrap());

        // Simulate remote delete
        assert_eq!(eng.mark_deleted(1001, &[10], 1700000200).unwrap(), 1);
    }

    // Reopen from disk and verify persistence
    let eng = AyuEngine::open(&dir).unwrap();
    let msg = eng.message_state(1001, 10).unwrap();
    assert!(msg.is_deleted);
    assert!(msg.was_ttl);
    assert_eq!(msg.text, "edited twice");
    assert_eq!(msg.edits.len(), 2);
    assert_eq!(msg.edits[0].previous_text, "initial secret");
    assert_eq!(msg.edits[1].previous_text, "edited once");
    assert!(msg.saved_media_path.is_some());

    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn config_persists_visual_profile_and_animations() {
    let dir = temp_dir("cfg");
    {
        let mut eng = AyuEngine::open(&dir).unwrap();
        let mut cfg = eng.config().clone();
        cfg.custom_phone_enabled = true;
        cfg.custom_phone = "+888 0000 9999".to_string();
        cfg.anim_speed = 1.45;
        cfg.bubble_radius = 22.0;
        eng.set_config(cfg).unwrap();
    }

    let eng = AyuEngine::open(&dir).unwrap();
    assert!(eng.config().custom_phone_enabled);
    assert_eq!(eng.config().custom_phone, "+888 0000 9999");
    assert_eq!(eng.config().anim_speed, 1.45);
    assert_eq!(eng.config().bubble_radius, 22.0);

    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn game_pin_defaults_and_updates() {
    let dir = temp_dir("pin");
    {
        let mut eng = AyuEngine::open(&dir).unwrap();
        assert_eq!(eng.config().game_pin, "210910");
        assert!(eng.verify_game_pin("210910"));
        assert!(!eng.verify_game_pin("000000"));
        assert!(!eng.set_game_pin("12").unwrap());
        assert!(!eng.set_game_pin("abcd").unwrap());
        assert!(eng.set_game_pin("778899").unwrap());
        assert!(eng.verify_game_pin("778899"));
        assert!(!eng.verify_game_pin("210910"));
    }

    let eng = AyuEngine::open(&dir).unwrap();
    assert!(eng.verify_game_pin("778899"));
    assert!(!eng.verify_game_pin("210910"));

    let _ = fs::remove_dir_all(&dir);
}
