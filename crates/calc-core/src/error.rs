use thiserror::Error;

#[derive(Debug, Error)]
pub enum VaultError {
    #[error("vault is locked")]
    Locked,
    #[error("invalid PIN or corrupted key material")]
    InvalidCredentials,
    #[error("corrupted vault container: {0}")]
    CorruptContainer(&'static str),
    #[error("item not found: {0}")]
    ItemNotFound(String),
    #[error("album not found: {0}")]
    AlbumNotFound(String),
    #[error("invalid argument: {0}")]
    InvalidInput(String),
    #[error("crypto error")]
    Crypto,
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),
    #[error("serialization error: {0}")]
    Json(#[from] serde_json::Error),
    #[error("image decode/encode error: {0}")]
    Image(#[from] image::ImageError),
}

pub type Result<T> = std::result::Result<T, VaultError>;
