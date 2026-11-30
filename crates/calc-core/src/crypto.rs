use std::io::{Read, Seek, SeekFrom, Write};

use argon2::{Algorithm, Argon2, Params, Version};
use chacha20poly1305::aead::{Aead, KeyInit, Payload};
use chacha20poly1305::{XChaCha20Poly1305, XNonce};
use zeroize::{Zeroize, ZeroizeOnDrop};

use crate::error::{Result, VaultError};

pub const CHUNK_FILE_MAGIC: [u8; 8] = *b"CVCH0001";
pub const CHUNK_HEADER_SIZE: usize = 64;
pub const DEFAULT_CHUNK_SIZE: usize = 64 * 1024;
pub const AEAD_TAG_SIZE: usize = 16;
pub const XNONCE_SIZE: usize = 24;

#[derive(Clone, Zeroize, ZeroizeOnDrop)]
pub struct SecretKey([u8; 32]);

impl SecretKey {
    pub fn from_bytes(bytes: [u8; 32]) -> Self {
        Self(bytes)
    }

    pub fn random() -> Result<Self> {
        let mut bytes = [0u8; 32];
        fill_random(&mut bytes)?;
        Ok(Self(bytes))
    }

    pub fn as_bytes(&self) -> &[u8; 32] {
        &self.0
    }
}

pub fn fill_random(buf: &mut [u8]) -> Result<()> {
    getrandom::getrandom(buf).map_err(|_| VaultError::Crypto)
}

pub fn derive_kek(
    pin: &str,
    salt: &[u8; 32],
    m_kib: u32,
    t_cost: u32,
    p_cost: u32,
) -> Result<SecretKey> {
    let params = Params::new(m_kib, t_cost, p_cost, Some(32)).map_err(|_| VaultError::Crypto)?;
    let argon2 = Argon2::new(Algorithm::Argon2id, Version::V0x13, params);
    let mut out = [0u8; 32];
    argon2
        .hash_password_into(pin.as_bytes(), salt, &mut out)
        .map_err(|_| VaultError::Crypto)?;
    Ok(SecretKey(out))
}

pub fn wrap_master_key(
    kek: &SecretKey,
    salt: &[u8; 32],
    master: &SecretKey,
) -> Result<([u8; XNONCE_SIZE], [u8; 48])> {
    let mut nonce = [0u8; XNONCE_SIZE];
    fill_random(&mut nonce)?;
    let mut aad = [0u8; 10 + 32];
    aad[..10].copy_from_slice(b"CV_WRAP_V1");
    aad[10..].copy_from_slice(salt);

    let cipher = XChaCha20Poly1305::new(kek.as_bytes().into());
    let ct = cipher
        .encrypt(
            XNonce::from_slice(&nonce),
            Payload {
                msg: master.as_bytes(),
                aad: &aad,
            },
        )
        .map_err(|_| VaultError::Crypto)?;
    let wrapped: [u8; 48] = ct.try_into().map_err(|_| VaultError::Crypto)?;
    Ok((nonce, wrapped))
}

pub fn unwrap_master_key(
    kek: &SecretKey,
    salt: &[u8; 32],
    nonce: &[u8; XNONCE_SIZE],
    wrapped: &[u8; 48],
) -> Result<SecretKey> {
    let mut aad = [0u8; 10 + 32];
    aad[..10].copy_from_slice(b"CV_WRAP_V1");
    aad[10..].copy_from_slice(salt);

    let cipher = XChaCha20Poly1305::new(kek.as_bytes().into());
    let mut pt = cipher
        .decrypt(
            XNonce::from_slice(nonce),
            Payload {
                msg: wrapped,
                aad: &aad,
            },
        )
        .map_err(|_| VaultError::InvalidCredentials)?;
    if pt.len() != 32 {
        pt.zeroize();
        return Err(VaultError::InvalidCredentials);
    }
    let mut raw = [0u8; 32];
    raw.copy_from_slice(&pt);
    pt.zeroize();
    Ok(SecretKey(raw))
}

pub fn encrypt_blob(
    key: &SecretKey,
    aad: &[u8],
    plaintext: &[u8],
) -> Result<([u8; XNONCE_SIZE], Vec<u8>)> {
    let mut nonce = [0u8; XNONCE_SIZE];
    fill_random(&mut nonce)?;
    let cipher = XChaCha20Poly1305::new(key.as_bytes().into());
    let ct = cipher
        .encrypt(
            XNonce::from_slice(&nonce),
            Payload {
                msg: plaintext,
                aad,
            },
        )
        .map_err(|_| VaultError::Crypto)?;
    Ok((nonce, ct))
}

pub fn decrypt_blob(
    key: &SecretKey,
    aad: &[u8],
    nonce: &[u8; XNONCE_SIZE],
    ciphertext: &[u8],
) -> Result<Vec<u8>> {
    let cipher = XChaCha20Poly1305::new(key.as_bytes().into());
    cipher
        .decrypt(
            XNonce::from_slice(nonce),
            Payload {
                msg: ciphertext,
                aad,
            },
        )
        .map_err(|_| VaultError::CorruptContainer("AEAD authentication failed"))
}

#[derive(Debug, Clone)]
pub struct ChunkHeader {
    pub plaintext_len: u64,
    pub chunk_size: u32,
    pub base_nonce: [u8; XNONCE_SIZE],
    pub item_id: [u8; 16],
}

impl ChunkHeader {
    pub fn encode(&self) -> [u8; CHUNK_HEADER_SIZE] {
        let mut buf = [0u8; CHUNK_HEADER_SIZE];
        buf[0..8].copy_from_slice(&CHUNK_FILE_MAGIC);
        buf[8..16].copy_from_slice(&self.plaintext_len.to_le_bytes());
        buf[16..20].copy_from_slice(&self.chunk_size.to_le_bytes());
        // [20..24] flags = 0
        buf[24..48].copy_from_slice(&self.base_nonce);
        buf[48..64].copy_from_slice(&self.item_id);
        buf
    }

    pub fn decode(buf: &[u8; CHUNK_HEADER_SIZE]) -> Result<Self> {
        if buf[0..8] != CHUNK_FILE_MAGIC {
            return Err(VaultError::CorruptContainer("invalid chunk header magic"));
        }
        let plaintext_len = u64::from_le_bytes(buf[8..16].try_into().unwrap());
        let chunk_size = u32::from_le_bytes(buf[16..20].try_into().unwrap());
        if chunk_size == 0 || chunk_size > 16 * 1024 * 1024 {
            return Err(VaultError::CorruptContainer("invalid chunk size"));
        }
        let mut base_nonce = [0u8; XNONCE_SIZE];
        base_nonce.copy_from_slice(&buf[24..48]);
        let mut item_id = [0u8; 16];
        item_id.copy_from_slice(&buf[48..64]);
        Ok(Self {
            plaintext_len,
            chunk_size,
            base_nonce,
            item_id,
        })
    }
}

fn derive_chunk_nonce(base_nonce: &[u8; XNONCE_SIZE], chunk_idx: u64) -> [u8; XNONCE_SIZE] {
    let mut nonce = *base_nonce;
    let idx_bytes = chunk_idx.to_le_bytes();
    for (slot, b) in nonce[16..24].iter_mut().zip(idx_bytes.iter()) {
        *slot ^= *b;
    }
    nonce
}

fn build_chunk_aad(item_id: &[u8; 16], chunk_idx: u64, is_last: bool) -> [u8; 25] {
    let mut aad = [0u8; 25];
    aad[0..16].copy_from_slice(item_id);
    aad[16..24].copy_from_slice(&chunk_idx.to_le_bytes());
    aad[24] = u8::from(is_last);
    aad
}

pub fn encrypt_stream<R: Read, W: Write>(
    key: &SecretKey,
    item_id: &[u8; 16],
    plaintext_len: u64,
    reader: &mut R,
    writer: &mut W,
) -> Result<()> {
    let mut base_nonce = [0u8; XNONCE_SIZE];
    fill_random(&mut base_nonce)?;
    let header = ChunkHeader {
        plaintext_len,
        chunk_size: DEFAULT_CHUNK_SIZE as u32,
        base_nonce,
        item_id: *item_id,
    };
    writer.write_all(&header.encode())?;

    if plaintext_len == 0 {
        writer.flush()?;
        return Ok(());
    }

    let cipher = XChaCha20Poly1305::new(key.as_bytes().into());
    let chunk_size = DEFAULT_CHUNK_SIZE as u64;
    let total_chunks = plaintext_len.div_ceil(chunk_size);
    let mut buf = vec![0u8; DEFAULT_CHUNK_SIZE];
    let mut remaining = plaintext_len;

    for chunk_idx in 0..total_chunks {
        let to_read = remaining.min(chunk_size) as usize;
        reader.read_exact(&mut buf[..to_read])?;
        remaining -= to_read as u64;
        let is_last = chunk_idx + 1 == total_chunks;
        let nonce = derive_chunk_nonce(&base_nonce, chunk_idx);
        let aad = build_chunk_aad(item_id, chunk_idx, is_last);
        let ct = cipher
            .encrypt(
                XNonce::from_slice(&nonce),
                Payload {
                    msg: &buf[..to_read],
                    aad: &aad,
                },
            )
            .map_err(|_| VaultError::Crypto)?;
        writer.write_all(&ct)?;
    }

    buf.zeroize();
    writer.flush()?;
    Ok(())
}

pub fn read_chunk_header<R: Read + Seek>(reader: &mut R) -> Result<ChunkHeader> {
    reader.seek(SeekFrom::Start(0))?;
    let mut raw = [0u8; CHUNK_HEADER_SIZE];
    reader.read_exact(&mut raw)?;
    ChunkHeader::decode(&raw)
}

pub fn read_decrypted_range<R: Read + Seek>(
    key: &SecretKey,
    reader: &mut R,
    offset: u64,
    requested_len: usize,
) -> Result<(u64, Vec<u8>)> {
    let header = read_chunk_header(reader)?;
    let total_len = header.plaintext_len;
    if offset >= total_len || requested_len == 0 {
        return Ok((total_len, Vec::new()));
    }

    let chunk_size = header.chunk_size as u64;
    let total_chunks = total_len.div_ceil(chunk_size);
    let actual_len = (total_len - offset).min(requested_len as u64) as usize;
    let end_exclusive = offset + actual_len as u64;

    let first_chunk = offset / chunk_size;
    let last_chunk = (end_exclusive - 1) / chunk_size;

    let cipher = XChaCha20Poly1305::new(key.as_bytes().into());
    let stride = chunk_size + AEAD_TAG_SIZE as u64;
    let mut out = Vec::with_capacity(actual_len);
    let mut ct_buf = Vec::with_capacity(stride as usize);

    for chunk_idx in first_chunk..=last_chunk {
        let chunk_plain_start = chunk_idx * chunk_size;
        let chunk_plain_len = if chunk_idx + 1 < total_chunks {
            chunk_size as usize
        } else {
            (total_len - chunk_plain_start) as usize
        };
        let chunk_ct_len = chunk_plain_len + AEAD_TAG_SIZE;
        let file_pos = CHUNK_HEADER_SIZE as u64 + chunk_idx * stride;

        reader.seek(SeekFrom::Start(file_pos))?;
        ct_buf.resize(chunk_ct_len, 0);
        reader.read_exact(&mut ct_buf)?;

        let is_last = chunk_idx + 1 == total_chunks;
        let nonce = derive_chunk_nonce(&header.base_nonce, chunk_idx);
        let aad = build_chunk_aad(&header.item_id, chunk_idx, is_last);
        let mut pt = cipher
            .decrypt(
                XNonce::from_slice(&nonce),
                Payload {
                    msg: &ct_buf,
                    aad: &aad,
                },
            )
            .map_err(|_| VaultError::CorruptContainer("chunk authentication failed"))?;

        let slice_start = offset.saturating_sub(chunk_plain_start) as usize;
        let slice_end = (end_exclusive - chunk_plain_start).min(chunk_plain_len as u64) as usize;
        out.extend_from_slice(&pt[slice_start..slice_end]);
        pt.zeroize();
    }

    ct_buf.zeroize();
    Ok((total_len, out))
}

pub fn decrypt_stream_to_writer<R: Read + Seek, W: Write>(
    key: &SecretKey,
    reader: &mut R,
    writer: &mut W,
) -> Result<u64> {
    let header = read_chunk_header(reader)?;
    let total_len = header.plaintext_len;
    if total_len == 0 {
        writer.flush()?;
        return Ok(0);
    }

    let chunk_size = header.chunk_size as u64;
    let total_chunks = total_len.div_ceil(chunk_size);
    let cipher = XChaCha20Poly1305::new(key.as_bytes().into());
    let mut ct_buf = Vec::with_capacity(chunk_size as usize + AEAD_TAG_SIZE);

    for chunk_idx in 0..total_chunks {
        let chunk_plain_len = if chunk_idx + 1 < total_chunks {
            chunk_size as usize
        } else {
            (total_len - chunk_idx * chunk_size) as usize
        };
        ct_buf.resize(chunk_plain_len + AEAD_TAG_SIZE, 0);
        reader.read_exact(&mut ct_buf)?;

        let is_last = chunk_idx + 1 == total_chunks;
        let nonce = derive_chunk_nonce(&header.base_nonce, chunk_idx);
        let aad = build_chunk_aad(&header.item_id, chunk_idx, is_last);
        let mut pt = cipher
            .decrypt(
                XNonce::from_slice(&nonce),
                Payload {
                    msg: &ct_buf,
                    aad: &aad,
                },
            )
            .map_err(|_| VaultError::CorruptContainer("chunk authentication failed"))?;
        writer.write_all(&pt)?;
        pt.zeroize();
    }

    ct_buf.zeroize();
    writer.flush()?;
    Ok(total_len)
}
