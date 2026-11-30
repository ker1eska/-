use std::collections::HashMap;
use std::fs::File;
use std::io::{BufRead, BufReader, Write};
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, RwLock};
use std::thread::{self, JoinHandle};

use crate::crypto::{fill_random, read_decrypted_range, SecretKey};
use crate::error::{Result, VaultError};
use crate::vault::VaultStore;

#[derive(Clone)]
pub struct StreamEntry {
    pub path: PathBuf,
    pub mime: String,
    pub size_bytes: u64,
}

#[derive(Clone)]
struct ActiveStreamState {
    key: SecretKey,
    token: String,
    media: HashMap<String, StreamEntry>,
    thumbs: HashMap<String, (PathBuf, String)>,
}

pub struct LoopbackStreamer {
    addr: SocketAddr,
    state: Arc<RwLock<Option<ActiveStreamState>>>,
    shutdown: Arc<AtomicBool>,
    handle: Option<JoinHandle<()>>,
}

impl LoopbackStreamer {
    pub fn start() -> Result<Self> {
        let listener = TcpListener::bind("127.0.0.1:0")?;
        let addr = listener.local_addr()?;
        let state: Arc<RwLock<Option<ActiveStreamState>>> = Arc::new(RwLock::new(None));
        let shutdown = Arc::new(AtomicBool::new(false));

        let state_bg = Arc::clone(&state);
        let shutdown_bg = Arc::clone(&shutdown);
        let handle = thread::spawn(move || {
            for stream_res in listener.incoming() {
                if shutdown_bg.load(Ordering::Acquire) {
                    break;
                }
                let Ok(stream) = stream_res else {
                    continue;
                };
                if shutdown_bg.load(Ordering::Acquire) {
                    break;
                }
                let state_conn = Arc::clone(&state_bg);
                thread::spawn(move || {
                    let _ = handle_connection(stream, &state_conn);
                });
            }
        });

        Ok(Self {
            addr,
            state,
            shutdown,
            handle: Some(handle),
        })
    }

    pub fn sync_from_vault(&self, vault: &VaultStore) -> Result<String> {
        let key = vault.master_key_clone()?;
        let index = vault.index()?;

        let mut media = HashMap::with_capacity(index.items.len());
        let mut thumbs = HashMap::with_capacity(index.items.len());
        for item in &index.items {
            media.insert(
                item.id.clone(),
                StreamEntry {
                    path: vault.root_dir().join(&item.blob_name),
                    mime: item.mime.clone(),
                    size_bytes: item.size_bytes,
                },
            );
            if let Some(t) = &item.thumb_name {
                thumbs.insert(
                    item.id.clone(),
                    (vault.root_dir().join(t), "image/jpeg".to_string()),
                );
            }
        }

        let mut guard = self.state.write().map_err(|_| VaultError::Crypto)?;
        let token = match guard.as_ref() {
            Some(existing) => existing.token.clone(),
            None => random_token()?,
        };
        *guard = Some(ActiveStreamState {
            key,
            token: token.clone(),
            media,
            thumbs,
        });
        Ok(token)
    }

    pub fn clear_session(&self) {
        if let Ok(mut guard) = self.state.write() {
            *guard = None;
        }
    }

    pub fn media_url(&self, item_id: &str) -> Option<String> {
        let guard = self.state.read().ok()?;
        let st = guard.as_ref()?;
        if !st.media.contains_key(item_id) {
            return None;
        }
        Some(format!(
            "http://127.0.0.1:{}/media/{}?token={}",
            self.addr.port(),
            item_id,
            st.token
        ))
    }

    pub fn thumb_url(&self, item_id: &str) -> Option<String> {
        let guard = self.state.read().ok()?;
        let st = guard.as_ref()?;
        if !st.media.contains_key(item_id) {
            return None;
        }
        Some(format!(
            "http://127.0.0.1:{}/thumb/{}?token={}",
            self.addr.port(),
            item_id,
            st.token
        ))
    }

    pub fn port(&self) -> u16 {
        self.addr.port()
    }
}

impl Drop for LoopbackStreamer {
    fn drop(&mut self) {
        self.clear_session();
        self.shutdown.store(true, Ordering::Release);
        let _ = TcpStream::connect(self.addr);
        if let Some(h) = self.handle.take() {
            let _ = h.join();
        }
    }
}

fn handle_connection(
    mut stream: TcpStream,
    state: &Arc<RwLock<Option<ActiveStreamState>>>,
) -> std::io::Result<()> {
    let mut reader = BufReader::new(stream.try_clone()?);
    let mut req_line = String::new();
    if reader.read_line(&mut req_line)? == 0 {
        return Ok(());
    }

    let mut parts = req_line.trim_end().split_whitespace();
    let method = parts.next().unwrap_or("");
    let target = parts.next().unwrap_or("");
    if method != "GET" && method != "HEAD" {
        return send_status(&mut stream, "405 Method Not Allowed", "method not allowed");
    }

    let mut range_hdr: Option<String> = None;
    loop {
        let mut line = String::new();
        if reader.read_line(&mut line)? == 0 {
            break;
        }
        let trimmed = line.trim();
        if trimmed.is_empty() {
            break;
        }
        if let Some((name, val)) = trimmed.split_once(':') {
            if name.trim().eq_ignore_ascii_case("Range") {
                range_hdr = Some(val.trim().to_string());
            }
        }
    }

    let (path, query) = target.split_once('?').unwrap_or((target, ""));
    let token_param = query
        .split('&')
        .filter_map(|kv| kv.split_once('='))
        .find(|(k, _)| *k == "token")
        .map(|(_, v)| v)
        .unwrap_or("");

    let snapshot = {
        let guard = state.read().ok();
        guard.and_then(|g| g.clone())
    };
    let Some(session) = snapshot else {
        return send_status(&mut stream, "403 Forbidden", "locked");
    };

    if !constant_time_eq(token_param.as_bytes(), session.token.as_bytes()) {
        return send_status(&mut stream, "403 Forbidden", "invalid token");
    }

    if let Some(id) = path.strip_prefix("/thumb/") {
        if let Some((tpath, mime)) = session.thumbs.get(id) {
            return serve_encrypted_file(&mut stream, &session.key, tpath, mime, None, method == "HEAD");
        }
        if let Some(entry) = session.media.get(id) {
            if entry.mime.starts_with("image/") {
                return serve_encrypted_file(
                    &mut stream,
                    &session.key,
                    &entry.path,
                    &entry.mime,
                    None,
                    method == "HEAD",
                );
            }
        }
        return send_status(&mut stream, "404 Not Found", "not found");
    }

    let Some(id) = path.strip_prefix("/media/") else {
        return send_status(&mut stream, "404 Not Found", "not found");
    };
    let Some(entry) = session.media.get(id) else {
        return send_status(&mut stream, "404 Not Found", "not found");
    };

    serve_encrypted_file(
        &mut stream,
        &session.key,
        &entry.path,
        &entry.mime,
        range_hdr.as_deref(),
        method == "HEAD",
    )
}

fn serve_encrypted_file(
    stream: &mut TcpStream,
    key: &SecretKey,
    path: &PathBuf,
    mime: &str,
    range_hdr: Option<&str>,
    is_head: bool,
) -> std::io::Result<()> {
    let mut file = match File::open(path) {
        Ok(f) => f,
        Err(_) => return send_status(stream, "404 Not Found", "blob missing"),
    };
    let Ok((total_len, _)) = read_decrypted_range(key, &mut file, 0, 0) else {
        return send_status(stream, "500 Internal Server Error", "decrypt header failed");
    };

    if total_len == 0 {
        let headers = format!(
            "HTTP/1.1 200 OK\r\nContent-Type: {}\r\nContent-Length: 0\r\nAccept-Ranges: bytes\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n",
            mime
        );
        stream.write_all(headers.as_bytes())?;
        return stream.flush();
    }

    let (status_line, start, end, is_partial) = match range_hdr.and_then(|h| parse_range(h, total_len)) {
        Some(Some((s, e))) => ("HTTP/1.1 206 Partial Content", s, e, true),
        Some(None) => {
            let headers = format!(
                "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */{}\r\nConnection: close\r\n\r\n",
                total_len
            );
            stream.write_all(headers.as_bytes())?;
            return stream.flush();
        }
        None => ("HTTP/1.1 200 OK", 0, total_len - 1, false),
    };

    let content_len = end - start + 1;
    let mut headers = format!(
        "{}\r\nContent-Type: {}\r\nContent-Length: {}\r\nAccept-Ranges: bytes\r\nCache-Control: no-store\r\nConnection: close\r\n",
        status_line, mime, content_len
    );
    if is_partial {
        headers.push_str(&format!(
            "Content-Range: bytes {}-{}/{}\r\n",
            start, end, total_len
        ));
    }
    headers.push_str("\r\n");
    stream.write_all(headers.as_bytes())?;
    if is_head {
        return stream.flush();
    }

    let mut pos = start;
    let mut remaining = content_len;
    const STREAM_SLICE: usize = 64 * 1024;

    while remaining > 0 {
        let want = remaining.min(STREAM_SLICE as u64) as usize;
        let Ok((_, chunk)) = read_decrypted_range(key, &mut file, pos, want) else {
            break;
        };
        if chunk.is_empty() {
            break;
        }
        stream.write_all(&chunk)?;
        pos += chunk.len() as u64;
        remaining -= chunk.len() as u64;
    }
    stream.flush()
}

/// Returns:
/// - `None` if header is not a valid `bytes=` spec
/// - `Some(None)` if unsatisfiable
/// - `Some(Some((start, end)))` inclusive range
fn parse_range(hdr: &str, total_len: u64) -> Option<Option<(u64, u64)>> {
    let spec = hdr.strip_prefix("bytes=")?.trim();
    if spec.contains(',') {
        // Multi-range not needed for AVPlayer/browsers; serve first or full
        return None;
    }
    let (start_s, end_s) = spec.split_once('-')?;
    if start_s.is_empty() {
        let suffix: u64 = end_s.parse().ok()?;
        if suffix == 0 || total_len == 0 {
            return Some(None);
        }
        let start = total_len.saturating_sub(suffix);
        return Some(Some((start, total_len - 1)));
    }
    let start: u64 = start_s.parse().ok()?;
    if start >= total_len {
        return Some(None);
    }
    let end = if end_s.is_empty() {
        total_len - 1
    } else {
        let parsed: u64 = end_s.parse().ok()?;
        if parsed < start {
            return Some(None);
        }
        parsed.min(total_len - 1)
    };
    Some(Some((start, end)))
}

fn send_status(stream: &mut TcpStream, status: &str, body: &str) -> std::io::Result<()> {
    let resp = format!(
        "HTTP/1.1 {}\r\nContent-Type: text/plain\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
        status,
        body.len(),
        body
    );
    stream.write_all(resp.as_bytes())?;
    stream.flush()
}

fn constant_time_eq(a: &[u8], b: &[u8]) -> bool {
    if a.len() != b.len() {
        return false;
    }
    let mut diff = 0u8;
    for (&x, &y) in a.iter().zip(b.iter()) {
        diff |= x ^ y;
    }
    diff == 0
}

fn random_token() -> Result<String> {
    let mut raw = [0u8; 24];
    fill_random(&mut raw)?;
    Ok(raw.iter().map(|b| format!("{:02x}", b)).collect())
}
