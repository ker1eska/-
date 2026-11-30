pub mod calculator;
pub mod crypto;
pub mod error;
pub mod stream_server;
pub mod vault;

use std::path::Path;

use calculator::{CalcKey, CalcSnapshot, CalculatorEngine, TriggerMode};
use error::{Result, VaultError};
use stream_server::LoopbackStreamer;
use vault::{Album, ImportRequest, MediaItem, VaultIndex, VaultSettingsSnapshot, VaultStore};

/// Unified facade pairing the Apple-faithful Calculator state machine,
/// the Argon2id + XChaCha20-Poly1305 encrypted VaultStore, and the
/// loopback Range media streamer.
pub struct CalcVaultApp {
    calc: CalculatorEngine,
    vault: VaultStore,
    streamer: LoopbackStreamer,
}

impl CalcVaultApp {
    pub fn open(storage_dir: impl AsRef<Path>) -> Result<Self> {
        let vault = VaultStore::open_or_init(storage_dir)?;
        let streamer = LoopbackStreamer::start()?;
        Ok(Self {
            calc: CalculatorEngine::new(),
            vault,
            streamer,
        })
    }

    pub fn press_key(&mut self, key_str: &str) -> Result<CalcSnapshot> {
        let key = CalcKey::parse(key_str)
            .ok_or_else(|| VaultError::InvalidInput(format!("unknown key: {key_str}")))?;

        let candidate = self
            .calc
            .press(key, self.vault.pin_len(), self.vault.trigger_mode());

        if let Some(pin) = candidate {
            if self.vault.unlock(&pin).is_ok() {
                let _ = self.streamer.sync_from_vault(&self.vault);
                self.calc.reset_all();
                return Ok(self.calc.snapshot(true));
            }
        }

        Ok(self.calc.snapshot(self.vault.is_unlocked()))
    }

    pub fn calc_snapshot(&self) -> CalcSnapshot {
        self.calc.snapshot(self.vault.is_unlocked())
    }

    pub fn is_unlocked(&self) -> bool {
        self.vault.is_unlocked()
    }

    pub fn lock(&mut self) {
        self.streamer.clear_session();
        self.vault.lock();
        self.calc.reset_all();
    }

    pub fn unlock_direct(&mut self, pin: &str) -> Result<()> {
        self.vault.unlock(pin)?;
        self.streamer.sync_from_vault(&self.vault)?;
        self.calc.reset_all();
        Ok(())
    }

    pub fn list_index(&self) -> Result<VaultIndex> {
        Ok(self.vault.index()?.clone())
    }

    pub fn settings(&self) -> Result<VaultSettingsSnapshot> {
        self.vault.settings()
    }

    pub fn change_pin(&mut self, old_pin: &str, new_pin: &str) -> Result<()> {
        self.vault.change_pin(old_pin, new_pin)
    }

    pub fn set_trigger_mode(&mut self, mode: TriggerMode) -> Result<()> {
        self.vault.set_trigger_mode(mode)
    }

    pub fn create_album(&mut self, name: &str) -> Result<Album> {
        self.vault.create_album(name)
    }

    pub fn delete_album(&mut self, album_id: &str) -> Result<()> {
        self.vault.delete_album(album_id)
    }

    pub fn move_item_to_album(&mut self, item_id: &str, album_id: Option<&str>) -> Result<()> {
        self.vault.move_item_to_album(item_id, album_id)
    }

    pub fn toggle_favorite(&mut self, item_id: &str) -> Result<bool> {
        self.vault.toggle_favorite(item_id)
    }

    pub fn import_file(
        &mut self,
        src_path: impl AsRef<Path>,
        thumb_path: Option<&Path>,
        req: ImportRequest<'_>,
    ) -> Result<MediaItem> {
        let item = self.vault.import_file(src_path, thumb_path, req)?;
        let _ = self.streamer.sync_from_vault(&self.vault);
        Ok(item)
    }

    pub fn import_bytes(&mut self, bytes: &[u8], req: ImportRequest<'_>) -> Result<MediaItem> {
        let item = self.vault.import_bytes(bytes, req)?;
        let _ = self.streamer.sync_from_vault(&self.vault);
        Ok(item)
    }

    pub fn read_item_bytes(&self, item_id: &str, prefer_thumb: bool) -> Result<Vec<u8>> {
        self.vault.read_item_bytes(item_id, prefer_thumb)
    }

    pub fn export_item_to_path(&self, item_id: &str, dest_path: impl AsRef<Path>) -> Result<u64> {
        self.vault.export_item_to_path(item_id, dest_path)
    }

    pub fn delete_item(&mut self, item_id: &str) -> Result<()> {
        self.vault.delete_item(item_id)?;
        let _ = self.streamer.sync_from_vault(&self.vault);
        Ok(())
    }

    pub fn stream_url(&self, item_id: &str) -> Result<String> {
        if !self.vault.is_unlocked() {
            return Err(VaultError::Locked);
        }
        self.streamer
            .media_url(item_id)
            .ok_or_else(|| VaultError::ItemNotFound(item_id.to_string()))
    }

    pub fn thumb_url(&self, item_id: &str) -> Result<String> {
        if !self.vault.is_unlocked() {
            return Err(VaultError::Locked);
        }
        self.streamer
            .thumb_url(item_id)
            .ok_or_else(|| VaultError::ItemNotFound(item_id.to_string()))
    }

    pub fn stream_port(&self) -> u16 {
        self.streamer.port()
    }
}
