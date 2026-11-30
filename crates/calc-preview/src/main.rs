use std::collections::HashMap;
use std::env;
use std::io::{BufRead, BufReader, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::thread;

use calc_core::calculator::TriggerMode;
use calc_core::vault::{ImportRequest, MediaType};
use calc_core::CalcVaultApp;
use serde::Deserialize;

const INDEX_HTML: &str = include_str!("ui.html");

#[derive(Deserialize)]
struct KeyReq {
    key: String,
}

#[derive(Deserialize)]
struct PinChangeReq {
    old_pin: String,
    new_pin: String,
}

#[derive(Deserialize)]
struct TriggerReq {
    mode: u8,
}

#[derive(Deserialize)]
struct AlbumReq {
    name: String,
}

#[derive(Deserialize)]
struct MoveReq {
    item_id: String,
    album_id: Option<String>,
}

fn main() {
    let storage_dir = env::args()
        .nth(1)
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("./vault_data"));

    let port: u16 = env::var("PORT")
        .ok()
        .and_then(|s| s.parse().ok())
        .unwrap_or(8787);

    let app = CalcVaultApp::open(&storage_dir).expect("failed to initialize vault");
    let shared = Arc::new(Mutex::new(app));

    let addr = format!("127.0.0.1:{port}");
    let listener = TcpListener::bind(&addr).expect("failed to bind preview server");
    println!("CalcVault Preview running at http://{addr}");
    println!("Vault storage dir: {}", storage_dir.display());
    println!("Default secret PIN: 210910");

    for stream in listener.incoming().flatten() {
        let app_ref = Arc::clone(&shared);
        thread::spawn(move || {
            let _ = handle_http(stream, &app_ref);
        });
    }
}

fn handle_http(mut stream: TcpStream, shared: &Arc<Mutex<CalcVaultApp>>) -> std::io::Result<()> {
    let mut reader = BufReader::new(stream.try_clone()?);
    let mut req_line = String::new();
    if reader.read_line(&mut req_line)? == 0 {
        return Ok(());
    }
    let mut parts = req_line.trim_end().split_whitespace();
    let method = parts.next().unwrap_or("");
    let target = parts.next().unwrap_or("");

    let mut content_length: usize = 0;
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
        if let Some((k, v)) = trimmed.split_once(':') {
            if k.trim().eq_ignore_ascii_case("Content-Length") {
                content_length = v.trim().parse().unwrap_or(0);
            } else if k.trim().eq_ignore_ascii_case("Range") {
                range_hdr = Some(v.trim().to_string());
            }
        }
    }

    if content_length > 512 * 1024 * 1024 {
        return send_json(&mut stream, "413 Payload Too Large", r#"{"error":"payload too large"}"#);
    }

    let mut body = vec![0u8; content_length];
    if content_length > 0 {
        reader.read_exact(&mut body)?;
    }

    let (path, query_str) = target.split_once('?').unwrap_or((target, ""));
    let query = parse_query(query_str);

    match (method, path) {
        ("GET", "/") => send_html(&mut stream, INDEX_HTML),
        ("GET", "/api/state") => {
            let guard = shared.lock().unwrap();
            let snap = guard.calc_snapshot();
            send_json(&mut stream, "200 OK", &serde_json::to_string(&snap).unwrap())
        }
        ("POST", "/api/key") => {
            let Ok(req) = serde_json::from_slice::<KeyReq>(&body) else {
                return send_json(&mut stream, "400 Bad Request", r#"{"error":"bad json"}"#);
            };
            let mut guard = shared.lock().unwrap();
            match guard.press_key(&req.key) {
                Ok(snap) => send_json(&mut stream, "200 OK", &serde_json::to_string(&snap).unwrap()),
                Err(e) => send_err(&mut stream, "400 Bad Request", &e.to_string()),
            }
        }
        ("POST", "/api/lock") => {
            let mut guard = shared.lock().unwrap();
            guard.lock();
            let snap = guard.calc_snapshot();
            send_json(&mut stream, "200 OK", &serde_json::to_string(&snap).unwrap())
        }
        ("GET", "/api/vault") => {
            let guard = shared.lock().unwrap();
            match (guard.list_index(), guard.settings()) {
                (Ok(idx), Ok(settings)) => {
                    let payload = serde_json::json!({ "index": idx, "settings": settings });
                    send_json(&mut stream, "200 OK", &payload.to_string())
                }
                (Err(e), _) | (_, Err(e)) => send_err(&mut stream, "403 Forbidden", &e.to_string()),
            }
        }
        ("POST", "/api/import") => {
            let name = query.get("name").cloned().unwrap_or_else(|| "media.bin".into());
            let mime = query
                .get("mime")
                .cloned()
                .unwrap_or_else(|| "application/octet-stream".into());
            let media_type = if query.get("type").map(|s| s.as_str()) == Some("video")
                || mime.starts_with("video/")
            {
                MediaType::Video
            } else {
                MediaType::Photo
            };
            let album_id = query.get("album_id").filter(|s| !s.is_empty()).cloned();

            let mut guard = shared.lock().unwrap();
            let res = guard.import_bytes(
                &body,
                ImportRequest {
                    media_type,
                    mime: &mime,
                    original_name: &name,
                    width: 0,
                    height: 0,
                    duration_ms: 0,
                    album_id: album_id.as_deref(),
                },
            );
            match res {
                Ok(item) => send_json(&mut stream, "200 OK", &serde_json::to_string(&item).unwrap()),
                Err(e) => send_err(&mut stream, "400 Bad Request", &e.to_string()),
            }
        }
        ("POST", "/api/album") => {
            let Ok(req) = serde_json::from_slice::<AlbumReq>(&body) else {
                return send_err(&mut stream, "400 Bad Request", "bad json");
            };
            let mut guard = shared.lock().unwrap();
            match guard.create_album(&req.name) {
                Ok(alb) => send_json(&mut stream, "200 OK", &serde_json::to_string(&alb).unwrap()),
                Err(e) => send_err(&mut stream, "400 Bad Request", &e.to_string()),
            }
        }
        ("POST", "/api/move") => {
            let Ok(req) = serde_json::from_slice::<MoveReq>(&body) else {
                return send_err(&mut stream, "400 Bad Request", "bad json");
            };
            let mut guard = shared.lock().unwrap();
            match guard.move_item_to_album(&req.item_id, req.album_id.as_deref()) {
                Ok(()) => send_json(&mut stream, "200 OK", r#"{"ok":true}"#),
                Err(e) => send_err(&mut stream, "400 Bad Request", &e.to_string()),
            }
        }
        ("POST", "/api/pin") => {
            let Ok(req) = serde_json::from_slice::<PinChangeReq>(&body) else {
                return send_err(&mut stream, "400 Bad Request", "bad json");
            };
            let mut guard = shared.lock().unwrap();
            match guard.change_pin(&req.old_pin, &req.new_pin) {
                Ok(()) => send_json(&mut stream, "200 OK", r#"{"ok":true}"#),
                Err(e) => send_err(&mut stream, "400 Bad Request", &e.to_string()),
            }
        }
        ("POST", "/api/trigger") => {
            let Ok(req) = serde_json::from_slice::<TriggerReq>(&body) else {
                return send_err(&mut stream, "400 Bad Request", "bad json");
            };
            let mut guard = shared.lock().unwrap();
            match guard.set_trigger_mode(TriggerMode::from_u8(req.mode)) {
                Ok(()) => send_json(&mut stream, "200 OK", r#"{"ok":true}"#),
                Err(e) => send_err(&mut stream, "400 Bad Request", &e.to_string()),
            }
        }
        _ if path.starts_with("/api/favorite/") && method == "POST" => {
            let id = path.strip_prefix("/api/favorite/").unwrap();
            let mut guard = shared.lock().unwrap();
            match guard.toggle_favorite(id) {
                Ok(fav) => send_json(&mut stream, "200 OK", &format!(r#"{{"favorite":{fav}}}"#)),
                Err(e) => send_err(&mut stream, "400 Bad Request", &e.to_string()),
            }
        }
        _ if path.starts_with("/api/item/") && method == "DELETE" => {
            let id = path.strip_prefix("/api/item/").unwrap();
            let mut guard = shared.lock().unwrap();
            match guard.delete_item(id) {
                Ok(()) => send_json(&mut stream, "200 OK", r#"{"ok":true}"#),
                Err(e) => send_err(&mut stream, "400 Bad Request", &e.to_string()),
            }
        }
        _ if path.starts_with("/api/thumb/") && method == "GET" => {
            let id = path.strip_prefix("/api/thumb/").unwrap();
            let guard = shared.lock().unwrap();
            match guard.read_item_bytes(id, true) {
                Ok(bytes) => send_bytes(&mut stream, "image/jpeg", &bytes),
                Err(e) => send_err(&mut stream, "404 Not Found", &e.to_string()),
            }
        }
        _ if path.starts_with("/api/stream/") && method == "GET" => {
            let id = path.strip_prefix("/api/stream/").unwrap();
            let stream_url = {
                let guard = shared.lock().unwrap();
                guard.stream_url(id)
            };
            match stream_url {
                Ok(url) => {
                    let hdr = format!(
                        "HTTP/1.1 307 Temporary Redirect\r\nLocation: {}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
                        url
                    );
                    let _ = range_hdr;
                    stream.write_all(hdr.as_bytes())?;
                    stream.flush()
                }
                Err(e) => send_err(&mut stream, "403 Forbidden", &e.to_string()),
            }
        }
        _ => send_err(&mut stream, "404 Not Found", "not found"),
    }
}

fn parse_query(q: &str) -> HashMap<String, String> {
    let mut map = HashMap::new();
    for pair in q.split('&') {
        if let Some((k, v)) = pair.split_once('=') {
            map.insert(percent_decode(k), percent_decode(v));
        }
    }
    map
}

fn percent_decode(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(hex) = std::str::from_utf8(&bytes[i + 1..i + 3]) {
                if let Ok(b) = u8::from_str_radix(hex, 16) {
                    out.push(b);
                    i += 3;
                    continue;
                }
            }
        } else if bytes[i] == b'+' {
            out.push(b' ');
            i += 1;
            continue;
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn send_html(stream: &mut TcpStream, html: &str) -> std::io::Result<()> {
    let hdr = format!(
        "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n",
        html.len()
    );
    stream.write_all(hdr.as_bytes())?;
    stream.write_all(html.as_bytes())?;
    stream.flush()
}

fn send_json(stream: &mut TcpStream, status: &str, json: &str) -> std::io::Result<()> {
    let hdr = format!(
        "HTTP/1.1 {}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n",
        status,
        json.len()
    );
    stream.write_all(hdr.as_bytes())?;
    stream.write_all(json.as_bytes())?;
    stream.flush()
}

fn send_err(stream: &mut TcpStream, status: &str, msg: &str) -> std::io::Result<()> {
    let body = serde_json::json!({ "error": msg }).to_string();
    send_json(stream, status, &body)
}

fn send_bytes(stream: &mut TcpStream, mime: &str, bytes: &[u8]) -> std::io::Result<()> {
    let hdr = format!(
        "HTTP/1.1 200 OK\r\nContent-Type: {}\r\nContent-Length: {}\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n",
        mime,
        bytes.len()
    );
    stream.write_all(hdr.as_bytes())?;
    stream.write_all(bytes)?;
    stream.flush()
}
