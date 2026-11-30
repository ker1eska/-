use std::collections::HashMap;
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

use crate::config::AyuModConfig;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct EditSnapshot {
    pub timestamp: i64,
    pub previous_text: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ArchivedMessage {
    pub chat_id: i64,
    pub message_id: i64,
    pub sender_name: String,
    pub is_outgoing: bool,
    pub timestamp: i64,
    pub text: String,
    pub media_kind: String,
    pub saved_media_path: Option<String>,
    pub is_deleted: bool,
    pub deleted_at: Option<i64>,
    pub was_ttl: bool,
    pub edits: Vec<EditSnapshot>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
struct ArchiveDisk {
    messages: Vec<ArchivedMessage>,
}

#[derive(Debug, thiserror::Error)]
pub enum TgCoreError {
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),
    #[error("JSON error: {0}")]
    Json(#[from] serde_json::Error),
}

pub type Result<T> = std::result::Result<T, TgCoreError>;

pub struct AyuEngine {
    root_dir: PathBuf,
    ttl_dir: PathBuf,
    config: AyuModConfig,
    messages: HashMap<(i64, i64), ArchivedMessage>,
    pending_writes: usize,
}

impl Drop for AyuEngine {
    fn drop(&mut self) {
        if self.pending_writes > 0 {
            let _ = self.flush_archive();
        }
    }
}

impl AyuEngine {
    pub fn open(root_dir: impl AsRef<Path>) -> Result<Self> {
        let root_dir = root_dir.as_ref().to_path_buf();
        let ttl_dir = root_dir.join("ttl_media");
        fs::create_dir_all(&ttl_dir)?;

        let config_path = root_dir.join("ayu_config.json");
        let config = if config_path.exists() {
            let data = fs::read(&config_path)?;
            serde_json::from_slice(&data).unwrap_or_default()
        } else {
            let def = AyuModConfig::default();
            write_atomic(&config_path, &serde_json::to_vec_pretty(&def)?)?;
            def
        };

        let archive_path = root_dir.join("ayu_archive.json");
        let mut messages = HashMap::new();
        if archive_path.exists() {
            if let Ok(data) = fs::read(&archive_path) {
                if let Ok(disk) = serde_json::from_slice::<ArchiveDisk>(&data) {
                    for msg in disk.messages {
                        messages.insert((msg.chat_id, msg.message_id), msg);
                    }
                }
            }
        }

        Ok(Self {
            root_dir,
            ttl_dir,
            config,
            messages,
            pending_writes: 0,
        })
    }

    pub fn config(&self) -> &AyuModConfig {
        &self.config
    }

    pub fn set_config(&mut self, mut next: AyuModConfig) -> Result<()> {
        if next.game_pin.trim().is_empty() {
            next.game_pin = self.config.game_pin.clone();
        }
        self.config = next;
        let path = self.root_dir.join("ayu_config.json");
        write_atomic(&path, &serde_json::to_vec_pretty(&self.config)?)
    }

    pub fn verify_game_pin(&self, candidate: &str) -> bool {
        let trimmed = candidate.trim();
        !trimmed.is_empty() && trimmed == self.config.game_pin
    }

    pub fn set_game_pin(&mut self, new_pin: &str) -> Result<bool> {
        let clean = new_pin.trim();
        if clean.len() < 4 || clean.len() > 12 || !clean.chars().all(|c| c.is_ascii_digit()) {
            return Ok(false);
        }
        self.config.game_pin = clean.to_string();
        let path = self.root_dir.join("ayu_config.json");
        write_atomic(&path, &serde_json::to_vec_pretty(&self.config)?)?;
        Ok(true)
    }

    pub fn record_message(
        &mut self,
        chat_id: i64,
        message_id: i64,
        sender_name: &str,
        is_outgoing: bool,
        timestamp: i64,
        text: &str,
        media_kind: &str,
        was_ttl: bool,
    ) -> Result<()> {
        let key = (chat_id, message_id);
        if let Some(existing) = self.messages.get_mut(&key) {
            if !text.is_empty() && existing.text != text && self.config.save_edit_history {
                let prev = std::mem::replace(&mut existing.text, text.to_string());
                if !prev.is_empty() {
                    existing.edits.push(EditSnapshot {
                        timestamp,
                        previous_text: prev,
                    });
                }
            }
            if !media_kind.is_empty() && existing.media_kind == "none" {
                existing.media_kind = media_kind.to_string();
            }
            if was_ttl {
                existing.was_ttl = true;
            }
        } else {
            self.messages.insert(
                key,
                ArchivedMessage {
                    chat_id,
                    message_id,
                    sender_name: sender_name.to_string(),
                    is_outgoing,
                    timestamp,
                    text: text.to_string(),
                    media_kind: media_kind.to_string(),
                    saved_media_path: None,
                    is_deleted: false,
                    deleted_at: None,
                    was_ttl,
                    edits: Vec::new(),
                },
            );
        }
        self.pending_writes += 1;
        if self.pending_writes >= 12 || was_ttl {
            self.flush_archive()?;
        }
        Ok(())
    }

    pub fn record_edit(
        &mut self,
        chat_id: i64,
        message_id: i64,
        edit_date: i64,
        new_text: &str,
    ) -> Result<bool> {
        if !self.config.save_edit_history {
            return Ok(false);
        }
        let key = (chat_id, message_id);
        let Some(entry) = self.messages.get_mut(&key) else {
            return Ok(false);
        };
        if entry.text == new_text {
            return Ok(false);
        }
        let prev = std::mem::replace(&mut entry.text, new_text.to_string());
        entry.edits.push(EditSnapshot {
            timestamp: edit_date,
            previous_text: prev,
        });
        self.flush_archive()?;
        Ok(true)
    }

    pub fn mark_deleted(
        &mut self,
        chat_id: i64,
        message_ids: &[i64],
        deleted_at: i64,
    ) -> Result<usize> {
        if !self.config.anti_delete {
            return Ok(0);
        }
        let mut count = 0;
        for &mid in message_ids {
            if let Some(entry) = self.messages.get_mut(&(chat_id, mid)) {
                if !entry.is_deleted {
                    entry.is_deleted = true;
                    entry.deleted_at = Some(deleted_at);
                    count += 1;
                }
            }
        }
        if count > 0 {
            self.flush_archive()?;
        }
        Ok(count)
    }

    pub fn rescue_media_file(
        &mut self,
        chat_id: i64,
        message_id: i64,
        src_path: impl AsRef<Path>,
    ) -> Result<Option<String>> {
        if !self.config.save_ttl_media {
            return Ok(None);
        }
        let src = src_path.as_ref();
        if !src.exists() {
            return Ok(None);
        }
        let ext = src.extension().and_then(|e| e.to_str()).unwrap_or("bin");
        let dest_name = format!("m_{}_{}.{}", chat_id, message_id, ext);
        let dest = self.ttl_dir.join(dest_name);
        if !dest.exists() {
            fs::copy(src, &dest)?;
        }
        let dest_str = dest.to_string_lossy().into_owned();
        if let Some(entry) = self.messages.get_mut(&(chat_id, message_id)) {
            entry.saved_media_path = Some(dest_str.clone());
            self.flush_archive()?;
        }
        Ok(Some(dest_str))
    }

    pub fn chat_archive(&self, chat_id: i64) -> Vec<ArchivedMessage> {
        let mut out: Vec<ArchivedMessage> = self
            .messages
            .values()
            .filter(|m| m.chat_id == chat_id && (m.is_deleted || !m.edits.is_empty() || m.was_ttl))
            .cloned()
            .collect();
        out.sort_by_key(|m| m.timestamp);
        out
    }

    pub fn message_state(&self, chat_id: i64, message_id: i64) -> Option<&ArchivedMessage> {
        self.messages.get(&(chat_id, message_id))
    }

    pub fn all_rescued(&self, limit: usize) -> Vec<ArchivedMessage> {
        let mut out: Vec<ArchivedMessage> = self
            .messages
            .values()
            .filter(|m| m.is_deleted || !m.edits.is_empty() || m.was_ttl)
            .cloned()
            .collect();
        out.sort_by(|a, b| {
            let ta = a.deleted_at.unwrap_or(a.timestamp);
            let tb = b.deleted_at.unwrap_or(b.timestamp);
            tb.cmp(&ta)
        });
        out.truncate(limit);
        out
    }

    pub fn clear_archive(&mut self) -> Result<()> {
        self.messages.clear();
        let _ = fs::remove_dir_all(&self.ttl_dir);
        fs::create_dir_all(&self.ttl_dir)?;
        self.flush_archive()
    }

    pub fn flush(&mut self) -> Result<()> {
        if self.pending_writes == 0 {
            return Ok(());
        }
        self.flush_archive()
    }

    fn flush_archive(&mut self) -> Result<()> {
        self.pending_writes = 0;
        let mut list: Vec<ArchivedMessage> = self.messages.values().cloned().collect();
        list.sort_by_key(|m| (m.chat_id, m.message_id));
        // Bound archive size reasonably to recent 5000 messages while always retaining deleted/edited/ttl
        if list.len() > 5000 {
            let mut kept: Vec<ArchivedMessage> = Vec::with_capacity(5000);
            let mut normal: Vec<ArchivedMessage> = Vec::new();
            for item in list {
                if item.is_deleted || !item.edits.is_empty() || item.was_ttl {
                    kept.push(item);
                } else {
                    normal.push(item);
                }
            }
            normal.sort_by_key(|m| std::cmp::Reverse(m.timestamp));
            let room = 5000usize.saturating_sub(kept.len());
            kept.extend(normal.into_iter().take(room));
            list = kept;
        }
        let disk = ArchiveDisk { messages: list };
        let path = self.root_dir.join("ayu_archive.json");
        write_atomic(&path, &serde_json::to_vec(&disk)?)
    }
}

fn write_atomic(path: &Path, bytes: &[u8]) -> Result<()> {
    let tmp = path.with_extension("json.tmp");
    {
        let mut f = OpenOptions::new()
            .create(true)
            .truncate(true)
            .write(true)
            .open(&tmp)?;
        f.write_all(bytes)?;
        f.sync_all()?;
    }
    fs::rename(&tmp, path)?;
    Ok(())
}
