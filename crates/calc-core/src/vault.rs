use std::fs::{self, File, OpenOptions};
use std::io::{BufReader, BufWriter, Cursor, Read, Write};
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use image::codecs::jpeg::JpegEncoder;
use image::GenericImageView;
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::calculator::TriggerMode;
use crate::crypto::{
    decrypt_blob, decrypt_stream_to_writer, derive_kek, encrypt_blob, encrypt_stream, fill_random,
    read_decrypted_range, unwrap_master_key, wrap_master_key, SecretKey, XNONCE_SIZE,
};
use crate::error::{Result, VaultError};

const INDEX_MAGIC: [u8; 8] = *b"CVIX0001";
const INDEX_FIXED_HEADER_LEN: usize = 156;
const INDEX_AAD: &[u8] = b"CV_INDEX_V1";
const DEFAULT_PIN: &str = "210910";
const DEFAULT_ARGON_M_KIB: u32 = 16384;
const DEFAULT_ARGON_T: u32 = 2;
const DEFAULT_ARGON_P: u32 = 1;
const THUMB_MAX_DIM: u32 = 420;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MediaType {
    Photo,
    Video,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Album {
    pub id: String,
    pub name: String,
    pub created_at: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MediaItem {
    pub id: String,
    pub media_type: MediaType,
    pub mime: String,
    pub original_name: String,
    pub created_at: u64,
    pub size_bytes: u64,
    pub width: u32,
    pub height: u32,
    pub duration_ms: u64,
    pub album_id: Option<String>,
    pub favorite: bool,
    pub blob_name: String,
    pub thumb_name: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct VaultIndex {
    pub albums: Vec<Album>,
    pub items: Vec<MediaItem>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VaultSettingsSnapshot {
    pub trigger_mode: TriggerMode,
    pub pin_len: usize,
    pub item_count: usize,
    pub album_count: usize,
    pub total_bytes: u64,
}

#[derive(Debug, Clone)]
pub struct ImportRequest<'a> {
    pub media_type: MediaType,
    pub mime: &'a str,
    pub original_name: &'a str,
    pub width: u32,
    pub height: u32,
    pub duration_ms: u64,
    pub album_id: Option<&'a str>,
}

#[derive(Clone)]
struct HeaderMeta {
    pin_len: u8,
    trigger_mode: TriggerMode,
    argon_m_kib: u32,
    argon_t: u32,
    argon_p: u32,
    salt: [u8; 32],
    wrap_nonce: [u8; XNONCE_SIZE],
    wrapped_master_key: [u8; 48],
    index_nonce: [u8; XNONCE_SIZE],
    encrypted_index: Vec<u8>,
}

pub struct VaultStore {
    root_dir: PathBuf,
    header: HeaderMeta,
    unlocked_key: Option<SecretKey>,
    index: Option<VaultIndex>,
}

impl VaultStore {
    pub fn open_or_init(root_dir: impl AsRef<Path>) -> Result<Self> {
        let root_dir = root_dir.as_ref().to_path_buf();
        fs::create_dir_all(&root_dir)?;
        let idx_path = root_dir.join("v0.idx");

        if !idx_path.exists() {
            let header = Self::create_fresh_header(DEFAULT_PIN, TriggerMode::Immediate)?;
            Self::write_header_atomic(&idx_path, &header)?;
            return Ok(Self {
                root_dir,
                header,
                unlocked_key: None,
                index: None,
            });
        }

        let header = Self::read_header(&idx_path)?;
        Ok(Self {
            root_dir,
            header,
            unlocked_key: None,
            index: None,
        })
    }

    pub fn root_dir(&self) -> &Path {
        &self.root_dir
    }

    pub fn pin_len(&self) -> usize {
        self.header.pin_len as usize
    }

    pub fn trigger_mode(&self) -> TriggerMode {
        self.header.trigger_mode
    }

    pub fn is_unlocked(&self) -> bool {
        self.unlocked_key.is_some() && self.index.is_some()
    }

    pub fn lock(&mut self) {
        self.unlocked_key = None;
        self.index = None;
    }

    pub fn unlock(&mut self, pin: &str) -> Result<()> {
        let kek = derive_kek(
            pin,
            &self.header.salt,
            self.header.argon_m_kib,
            self.header.argon_t,
            self.header.argon_p,
        )?;
        let master = unwrap_master_key(
            &kek,
            &self.header.salt,
            &self.header.wrap_nonce,
            &self.header.wrapped_master_key,
        )?;
        let pt = decrypt_blob(
            &master,
            INDEX_AAD,
            &self.header.index_nonce,
            &self.header.encrypted_index,
        )?;
        let index: VaultIndex = serde_json::from_slice(&pt)?;
        self.unlocked_key = Some(master);
        self.index = Some(index);
        Ok(())
    }

    pub fn master_key_clone(&self) -> Result<SecretKey> {
        self.unlocked_key.clone().ok_or(VaultError::Locked)
    }

    pub fn index(&self) -> Result<&VaultIndex> {
        self.index.as_ref().ok_or(VaultError::Locked)
    }

    pub fn settings(&self) -> Result<VaultSettingsSnapshot> {
        let index = self.index()?;
        let total_bytes = index.items.iter().map(|i| i.size_bytes).sum();
        Ok(VaultSettingsSnapshot {
            trigger_mode: self.header.trigger_mode,
            pin_len: self.header.pin_len as usize,
            item_count: index.items.len(),
            album_count: index.albums.len(),
            total_bytes,
        })
    }

    pub fn change_pin(&mut self, old_pin: &str, new_pin: &str) -> Result<()> {
        if !self.is_unlocked() {
            return Err(VaultError::Locked);
        }
        validate_pin(new_pin)?;

        // Verify old PIN before rotating wrap
        let old_kek = derive_kek(
            old_pin,
            &self.header.salt,
            self.header.argon_m_kib,
            self.header.argon_t,
            self.header.argon_p,
        )?;
        let _verified = unwrap_master_key(
            &old_kek,
            &self.header.salt,
            &self.header.wrap_nonce,
            &self.header.wrapped_master_key,
        )?;

        let master = self.unlocked_key.as_ref().ok_or(VaultError::Locked)?;
        let mut new_salt = [0u8; 32];
        fill_random(&mut new_salt)?;
        let new_kek = derive_kek(
            new_pin,
            &new_salt,
            self.header.argon_m_kib,
            self.header.argon_t,
            self.header.argon_p,
        )?;
        let (wrap_nonce, wrapped_master_key) = wrap_master_key(&new_kek, &new_salt, master)?;

        self.header.salt = new_salt;
        self.header.wrap_nonce = wrap_nonce;
        self.header.wrapped_master_key = wrapped_master_key;
        self.header.pin_len = new_pin.len() as u8;
        self.persist_header()
    }

    pub fn set_trigger_mode(&mut self, mode: TriggerMode) -> Result<()> {
        if !self.is_unlocked() {
            return Err(VaultError::Locked);
        }
        self.header.trigger_mode = mode;
        self.persist_header()
    }

    pub fn create_album(&mut self, name: &str) -> Result<Album> {
        let trimmed = name.trim();
        if trimmed.is_empty() {
            return Err(VaultError::InvalidInput("album name is empty".into()));
        }
        let album = Album {
            id: random_hex_16()?,
            name: trimmed.to_string(),
            created_at: unix_now(),
        };
        {
            let idx = self.index.as_mut().ok_or(VaultError::Locked)?;
            idx.albums.push(album.clone());
        }
        self.save_index()?;
        Ok(album)
    }

    pub fn delete_album(&mut self, album_id: &str) -> Result<()> {
        {
            let idx = self.index.as_mut().ok_or(VaultError::Locked)?;
            let before = idx.albums.len();
            idx.albums.retain(|a| a.id != album_id);
            if idx.albums.len() == before {
                return Err(VaultError::AlbumNotFound(album_id.to_string()));
            }
            for item in &mut idx.items {
                if item.album_id.as_deref() == Some(album_id) {
                    item.album_id = None;
                }
            }
        }
        self.save_index()
    }

    pub fn move_item_to_album(&mut self, item_id: &str, album_id: Option<&str>) -> Result<()> {
        {
            let idx = self.index.as_mut().ok_or(VaultError::Locked)?;
            if let Some(aid) = album_id {
                if !idx.albums.iter().any(|a| a.id == aid) {
                    return Err(VaultError::AlbumNotFound(aid.to_string()));
                }
            }
            let item = idx
                .items
                .iter_mut()
                .find(|i| i.id == item_id)
                .ok_or_else(|| VaultError::ItemNotFound(item_id.to_string()))?;
            item.album_id = album_id.map(|s| s.to_string());
        }
        self.save_index()
    }

    pub fn toggle_favorite(&mut self, item_id: &str) -> Result<bool> {
        let new_state;
        {
            let idx = self.index.as_mut().ok_or(VaultError::Locked)?;
            let item = idx
                .items
                .iter_mut()
                .find(|i| i.id == item_id)
                .ok_or_else(|| VaultError::ItemNotFound(item_id.to_string()))?;
            item.favorite = !item.favorite;
            new_state = item.favorite;
        }
        self.save_index()?;
        Ok(new_state)
    }

    pub fn import_file(
        &mut self,
        src_path: impl AsRef<Path>,
        thumb_path: Option<&Path>,
        req: ImportRequest<'_>,
    ) -> Result<MediaItem> {
        let master = self.unlocked_key.clone().ok_or(VaultError::Locked)?;
        let src_path = src_path.as_ref();
        let meta = fs::metadata(src_path)?;
        let size_bytes = meta.len();

        let uuid = Uuid::new_v4();
        let item_id = uuid.simple().to_string();
        let blob_name = format!("b_{}.dat", random_hex_16()?);
        let blob_path = self.root_dir.join(&blob_name);

        let mut reader = BufReader::new(File::open(src_path)?);
        let mut writer = BufWriter::new(
            OpenOptions::new()
                .create_new(true)
                .write(true)
                .open(&blob_path)?,
        );
        if let Err(err) = encrypt_stream(&master, uuid.as_bytes(), size_bytes, &mut reader, &mut writer) {
            let _ = fs::remove_file(&blob_path);
            return Err(err);
        }

        let mut width = req.width;
        let mut height = req.height;
        let mut thumb_name: Option<String> = None;

        if let Some(tp) = thumb_path {
            if let Ok(thumb_bytes) = fs::read(tp) {
                if !thumb_bytes.is_empty() {
                    if let Ok(name) = self.write_encrypted_thumb(&master, uuid.as_bytes(), &thumb_bytes) {
                        thumb_name = Some(name);
                    }
                }
            }
        } else if req.media_type == MediaType::Photo && size_bytes <= 64 * 1024 * 1024 {
            if let Ok(raw_img) = fs::read(src_path) {
                if let Ok((w, h, jpg)) = make_jpeg_thumbnail(&raw_img) {
                    if width == 0 {
                        width = w;
                    }
                    if height == 0 {
                        height = h;
                    }
                    if let Ok(name) = self.write_encrypted_thumb(&master, uuid.as_bytes(), &jpg) {
                        thumb_name = Some(name);
                    }
                }
            }
        }

        let item = MediaItem {
            id: item_id,
            media_type: req.media_type,
            mime: req.mime.to_string(),
            original_name: req.original_name.to_string(),
            created_at: unix_now(),
            size_bytes,
            width,
            height,
            duration_ms: req.duration_ms,
            album_id: req.album_id.map(|s| s.to_string()),
            favorite: false,
            blob_name,
            thumb_name,
        };

        {
            let idx = self.index.as_mut().ok_or(VaultError::Locked)?;
            if let Some(aid) = &item.album_id {
                if !idx.albums.iter().any(|a| &a.id == aid) {
                    return Err(VaultError::AlbumNotFound(aid.clone()));
                }
            }
            idx.items.insert(0, item.clone());
        }
        self.save_index()?;
        Ok(item)
    }

    pub fn import_bytes(&mut self, bytes: &[u8], req: ImportRequest<'_>) -> Result<MediaItem> {
        let master = self.unlocked_key.clone().ok_or(VaultError::Locked)?;
        let size_bytes = bytes.len() as u64;

        let uuid = Uuid::new_v4();
        let item_id = uuid.simple().to_string();
        let blob_name = format!("b_{}.dat", random_hex_16()?);
        let blob_path = self.root_dir.join(&blob_name);

        let mut cursor = Cursor::new(bytes);
        let mut writer = BufWriter::new(
            OpenOptions::new()
                .create_new(true)
                .write(true)
                .open(&blob_path)?,
        );
        if let Err(err) = encrypt_stream(&master, uuid.as_bytes(), size_bytes, &mut cursor, &mut writer) {
            let _ = fs::remove_file(&blob_path);
            return Err(err);
        }

        let mut width = req.width;
        let mut height = req.height;
        let mut thumb_name = None;

        if req.media_type == MediaType::Photo {
            if let Ok((w, h, jpg)) = make_jpeg_thumbnail(bytes) {
                if width == 0 {
                    width = w;
                }
                if height == 0 {
                    height = h;
                }
                if let Ok(name) = self.write_encrypted_thumb(&master, uuid.as_bytes(), &jpg) {
                    thumb_name = Some(name);
                }
            }
        }

        let item = MediaItem {
            id: item_id,
            media_type: req.media_type,
            mime: req.mime.to_string(),
            original_name: req.original_name.to_string(),
            created_at: unix_now(),
            size_bytes,
            width,
            height,
            duration_ms: req.duration_ms,
            album_id: req.album_id.map(|s| s.to_string()),
            favorite: false,
            blob_name,
            thumb_name,
        };

        {
            let idx = self.index.as_mut().ok_or(VaultError::Locked)?;
            idx.items.insert(0, item.clone());
        }
        self.save_index()?;
        Ok(item)
    }

    pub fn read_item_bytes(&self, item_id: &str, prefer_thumb: bool) -> Result<Vec<u8>> {
        let master = self.unlocked_key.as_ref().ok_or(VaultError::Locked)?;
        let item = self.find_item(item_id)?;
        let rel = if prefer_thumb {
            item.thumb_name.as_deref().unwrap_or(&item.blob_name)
        } else {
            &item.blob_name
        };
        let path = self.root_dir.join(rel);
        let mut reader = BufReader::new(File::open(path)?);
        let mut out = Vec::new();
        decrypt_stream_to_writer(master, &mut reader, &mut out)?;
        Ok(out)
    }

    pub fn read_item_range(&self, item_id: &str, offset: u64, len: usize) -> Result<(u64, Vec<u8>)> {
        let master = self.unlocked_key.as_ref().ok_or(VaultError::Locked)?;
        let item = self.find_item(item_id)?;
        let path = self.root_dir.join(&item.blob_name);
        let mut reader = File::open(path)?;
        read_decrypted_range(master, &mut reader, offset, len)
    }

    pub fn export_item_to_path(&self, item_id: &str, dest_path: impl AsRef<Path>) -> Result<u64> {
        let master = self.unlocked_key.as_ref().ok_or(VaultError::Locked)?;
        let item = self.find_item(item_id)?;
        let path = self.root_dir.join(&item.blob_name);
        let mut reader = BufReader::new(File::open(path)?);
        let mut writer = BufWriter::new(File::create(dest_path)?);
        decrypt_stream_to_writer(master, &mut reader, &mut writer)
    }

    pub fn delete_item(&mut self, item_id: &str) -> Result<()> {
        let removed = {
            let idx = self.index.as_mut().ok_or(VaultError::Locked)?;
            let pos = idx
                .items
                .iter()
                .position(|i| i.id == item_id)
                .ok_or_else(|| VaultError::ItemNotFound(item_id.to_string()))?;
            idx.items.remove(pos)
        };
        self.save_index()?;
        let _ = fs::remove_file(self.root_dir.join(&removed.blob_name));
        if let Some(t) = removed.thumb_name {
            let _ = fs::remove_file(self.root_dir.join(t));
        }
        Ok(())
    }

    pub fn blob_path_for(&self, item_id: &str) -> Result<(PathBuf, String, u64)> {
        let item = self.find_item(item_id)?;
        Ok((
            self.root_dir.join(&item.blob_name),
            item.mime.clone(),
            item.size_bytes,
        ))
    }

    pub fn thumb_path_for(&self, item_id: &str) -> Result<(PathBuf, String)> {
        let item = self.find_item(item_id)?;
        match &item.thumb_name {
            Some(t) => Ok((self.root_dir.join(t), "image/jpeg".to_string())),
            None => Ok((self.root_dir.join(&item.blob_name), item.mime.clone())),
        }
    }

    fn find_item(&self, item_id: &str) -> Result<&MediaItem> {
        let idx = self.index()?;
        idx.items
            .iter()
            .find(|i| i.id == item_id)
            .ok_or_else(|| VaultError::ItemNotFound(item_id.to_string()))
    }

    fn write_encrypted_thumb(
        &self,
        master: &SecretKey,
        item_uuid: &[u8; 16],
        thumb_bytes: &[u8],
    ) -> Result<String> {
        let thumb_name = format!("t_{}.dat", random_hex_16()?);
        let thumb_path = self.root_dir.join(&thumb_name);
        let mut cursor = Cursor::new(thumb_bytes);
        let mut writer = BufWriter::new(
            OpenOptions::new()
                .create_new(true)
                .write(true)
                .open(&thumb_path)?,
        );
        if let Err(err) = encrypt_stream(master, item_uuid, thumb_bytes.len() as u64, &mut cursor, &mut writer) {
            let _ = fs::remove_file(&thumb_path);
            return Err(err);
        }
        Ok(thumb_name)
    }

    fn save_index(&mut self) -> Result<()> {
        let master = self.unlocked_key.as_ref().ok_or(VaultError::Locked)?;
        let idx = self.index.as_ref().ok_or(VaultError::Locked)?;
        let json = serde_json::to_vec(idx)?;
        let (index_nonce, encrypted_index) = encrypt_blob(master, INDEX_AAD, &json)?;
        self.header.index_nonce = index_nonce;
        self.header.encrypted_index = encrypted_index;
        self.persist_header()
    }

    fn persist_header(&self) -> Result<()> {
        let idx_path = self.root_dir.join("v0.idx");
        Self::write_header_atomic(&idx_path, &self.header)
    }

    fn create_fresh_header(pin: &str, trigger_mode: TriggerMode) -> Result<HeaderMeta> {
        validate_pin(pin)?;
        let mut salt = [0u8; 32];
        fill_random(&mut salt)?;
        let kek = derive_kek(
            pin,
            &salt,
            DEFAULT_ARGON_M_KIB,
            DEFAULT_ARGON_T,
            DEFAULT_ARGON_P,
        )?;
        let master = SecretKey::random()?;
        let (wrap_nonce, wrapped_master_key) = wrap_master_key(&kek, &salt, &master)?;
        let empty_index = serde_json::to_vec(&VaultIndex::default())?;
        let (index_nonce, encrypted_index) = encrypt_blob(&master, INDEX_AAD, &empty_index)?;

        Ok(HeaderMeta {
            pin_len: pin.len() as u8,
            trigger_mode,
            argon_m_kib: DEFAULT_ARGON_M_KIB,
            argon_t: DEFAULT_ARGON_T,
            argon_p: DEFAULT_ARGON_P,
            salt,
            wrap_nonce,
            wrapped_master_key,
            index_nonce,
            encrypted_index,
        })
    }

    fn write_header_atomic(path: &Path, header: &HeaderMeta) -> Result<()> {
        let tmp_path = path.with_extension("idx.tmp");
        let index_len: u32 = header
            .encrypted_index
            .len()
            .try_into()
            .map_err(|_| VaultError::CorruptContainer("index too large"))?;

        let mut buf = Vec::with_capacity(INDEX_FIXED_HEADER_LEN + header.encrypted_index.len());
        buf.extend_from_slice(&INDEX_MAGIC);
        buf.push(1); // version
        buf.push(header.pin_len);
        buf.push(header.trigger_mode as u8);
        buf.push(0); // reserved
        buf.extend_from_slice(&header.argon_m_kib.to_le_bytes());
        buf.extend_from_slice(&header.argon_t.to_le_bytes());
        buf.extend_from_slice(&header.argon_p.to_le_bytes());
        buf.extend_from_slice(&header.salt);
        buf.extend_from_slice(&header.wrap_nonce);
        buf.extend_from_slice(&header.wrapped_master_key);
        buf.extend_from_slice(&header.index_nonce);
        buf.extend_from_slice(&index_len.to_le_bytes());
        buf.extend_from_slice(&header.encrypted_index);

        {
            let mut f = OpenOptions::new()
                .create(true)
                .truncate(true)
                .write(true)
                .open(&tmp_path)?;
            f.write_all(&buf)?;
            f.sync_all()?;
        }
        fs::rename(&tmp_path, path)?;
        Ok(())
    }

    fn read_header(path: &Path) -> Result<HeaderMeta> {
        let mut f = File::open(path)?;
        let mut fixed = [0u8; INDEX_FIXED_HEADER_LEN];
        f.read_exact(&mut fixed)?;
        if fixed[0..8] != INDEX_MAGIC {
            return Err(VaultError::CorruptContainer("invalid index magic"));
        }
        if fixed[8] != 1 {
            return Err(VaultError::CorruptContainer("unsupported index version"));
        }
        let pin_len = fixed[9];
        let trigger_mode = TriggerMode::from_u8(fixed[10]);
        let argon_m_kib = u32::from_le_bytes(fixed[12..16].try_into().unwrap());
        let argon_t = u32::from_le_bytes(fixed[16..20].try_into().unwrap());
        let argon_p = u32::from_le_bytes(fixed[20..24].try_into().unwrap());
        let mut salt = [0u8; 32];
        salt.copy_from_slice(&fixed[24..56]);
        let mut wrap_nonce = [0u8; XNONCE_SIZE];
        wrap_nonce.copy_from_slice(&fixed[56..80]);
        let mut wrapped_master_key = [0u8; 48];
        wrapped_master_key.copy_from_slice(&fixed[80..128]);
        let mut index_nonce = [0u8; XNONCE_SIZE];
        index_nonce.copy_from_slice(&fixed[128..152]);
        let index_len = u32::from_le_bytes(fixed[152..156].try_into().unwrap()) as usize;

        if !(16..=64 * 1024 * 1024).contains(&index_len) {
            return Err(VaultError::CorruptContainer("invalid encrypted index length"));
        }
        let mut encrypted_index = vec![0u8; index_len];
        f.read_exact(&mut encrypted_index)?;

        Ok(HeaderMeta {
            pin_len,
            trigger_mode,
            argon_m_kib,
            argon_t,
            argon_p,
            salt,
            wrap_nonce,
            wrapped_master_key,
            index_nonce,
            encrypted_index,
        })
    }
}

pub fn validate_pin(pin: &str) -> Result<()> {
    if !(4..=9).contains(&pin.len()) || !pin.chars().all(|c| c.is_ascii_digit()) {
        return Err(VaultError::InvalidInput(
            "PIN must be 4 to 9 ASCII digits".into(),
        ));
    }
    Ok(())
}

fn make_jpeg_thumbnail(raw_bytes: &[u8]) -> Result<(u32, u32, Vec<u8>)> {
    let img = image::load_from_memory(raw_bytes)?;
    let (w, h) = img.dimensions();
    let thumb = img.thumbnail(THUMB_MAX_DIM, THUMB_MAX_DIM).to_rgb8();
    let mut out = Vec::new();
    let mut encoder = JpegEncoder::new_with_quality(&mut out, 82);
    encoder.encode_image(&thumb)?;
    Ok((w, h, out))
}

fn random_hex_16() -> Result<String> {
    let mut raw = [0u8; 8];
    fill_random(&mut raw)?;
    Ok(raw.iter().map(|b| format!("{:02x}", b)).collect())
}

fn unix_now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}
