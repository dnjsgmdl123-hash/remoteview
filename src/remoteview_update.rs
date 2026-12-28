//! RemoteView(관제용) 업데이트.
//!
//! 정해진 주소에서 서명된 목록을 읽고, 바뀐 파일만 교체한 뒤 다시 켠다.
//! 올려 둔 곳이 뚫려도 서명 키가 없으면 가짜 파일을 설치할 수 없다.

use hbb_common::{anyhow::anyhow, bail, log, sodiumoxide::crypto::sign, ResultType};
use serde_derive::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    io::Read,
    path::{Path, PathBuf},
    sync::Mutex,
    time::Duration,
};

const PUBLIC_KEY: &str = "WXqJuo15a/0KEt6t30CIBQlhvAAe5AyVEx26YA8kHQY=";
const SIGN_PREFIX: &str = "RemoteView-update-v1\n";
/// 지금 설치된 버전과 새 버전을 찾을 주소가 적힌 파일.
pub const INFO_FILE: &str = "update.json";
const MANIFEST_FILE: &str = "latest.json";
const OLD_SUFFIX: &str = ".rvold";
const STAGING: &str = ".rvupdate";
const WAIT_PID: &str = "REMOTEVIEW_WAIT_PID";
const MAX_MANIFEST: u64 = 1024 * 1024;
const MAX_PACKAGE: u64 = 200 * 1024 * 1024;
const MAX_CONTENT: u64 = 400 * 1024 * 1024;

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct Info {
    #[serde(default)]
    pub build: u64,
    #[serde(default)]
    pub url: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct Signed {
    manifest: String,
    sig: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Manifest {
    pub build: u64,
    #[serde(default)]
    pub notes: String,
    package: String,
    size: u64,
    sha256: String,
    files: Vec<FileEntry>,
}

/// 꾸러미에는 파일 내용이 이 순서대로 이어 붙어 있다.
#[derive(Debug, Clone, Serialize, Deserialize)]
struct FileEntry {
    path: String,
    size: u64,
    sha256: String,
}

#[derive(Debug, Clone, Default, Serialize)]
struct State {
    /// "", "running", "ready", "error"
    phase: &'static str,
    percent: u64,
    error: String,
}

lazy_static::lazy_static! {
    static ref STATE: Mutex<State> = Default::default();
}

fn set_state(phase: &'static str, percent: u64, error: String) {
    *STATE.lock().unwrap() = State { phase, percent, error };
}

pub fn state_json() -> String {
    serde_json::to_string(&*STATE.lock().unwrap()).unwrap_or_default()
}

fn app_dir() -> ResultType<PathBuf> {
    std::env::current_exe()?
        .parent()
        .map(Path::to_path_buf)
        .ok_or_else(|| anyhow!("프로그램 폴더를 찾지 못했습니다"))
}

fn info_in(dir: &Path) -> Info {
    std::fs::read(dir.join(INFO_FILE))
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default()
}

fn sha256(data: &[u8]) -> String {
    Sha256::digest(data)
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}

fn open_manifest(raw: &[u8], key: &sign::PublicKey) -> ResultType<Manifest> {
    let signed: Signed = serde_json::from_slice(raw)?;
    let sig = crate::decode64(&signed.sig)?;
    let sig = sign::Signature::from_bytes(&sig).map_err(|_| anyhow!("서명이 올바르지 않습니다"))?;
    let message = format!("{SIGN_PREFIX}{}", signed.manifest);
    if !sign::verify_detached(&sig, message.as_bytes(), key) {
        bail!("서명이 맞지 않는 업데이트라서 설치하지 않습니다");
    }
    let manifest: Manifest = serde_json::from_str(&signed.manifest)?;
    if manifest.size > MAX_PACKAGE || manifest.files.iter().map(|f| f.size).sum::<u64>() > MAX_CONTENT
    {
        bail!("업데이트가 너무 큽니다");
    }
    if !is_plain_name(&manifest.package) {
        bail!("잘못된 꾸러미 이름입니다");
    }
    for f in &manifest.files {
        safe_path(&f.path)?;
    }
    Ok(manifest)
}

fn is_plain_name(name: &str) -> bool {
    !name.is_empty()
        && !name.starts_with('.')
        && !name.ends_with(['.', ' '])
        && !name
            .chars()
            .any(|c| c.is_control() || "\\/:*?\"<>|".contains(c))
}

/// 프로그램 폴더 밖으로 나가거나 역할을 바꾸는 파일은 받지 않는다.
fn safe_path(path: &str) -> ResultType<PathBuf> {
    let parts: Vec<_> = path.split('/').collect();
    if !parts.iter().all(|p| is_plain_name(p))
        || path.eq_ignore_ascii_case(crate::remoteview::HOST_MARKER)
    {
        bail!("허용하지 않는 파일입니다: {path}");
    }
    Ok(parts.iter().collect())
}

fn fetch(url: &str, limit: u64, progress: impl Fn(u64)) -> ResultType<Vec<u8>> {
    use crate::hbbs_http::{create_http_client_with_url, create_http_client_with_url_strict};
    // 이 PC 안에서 시험할 때만 http 를 허용한다.
    let client = if url.starts_with("http://127.0.0.1:") {
        create_http_client_with_url(url)
    } else {
        create_http_client_with_url_strict(url)?
    };
    let mut res = client
        .get(url)
        .timeout(Duration::from_secs(900))
        .send()?
        .error_for_status()?;
    let mut out = Vec::new();
    let mut buf = vec![0u8; 64 * 1024];
    loop {
        let n = res.read(&mut buf)?;
        if n == 0 {
            return Ok(out);
        }
        out.extend_from_slice(&buf[..n]);
        if out.len() as u64 > limit {
            bail!("받은 파일이 예상보다 큽니다");
        }
        progress(out.len() as u64);
    }
}

/// 새 버전이 있으면 목록을 돌려준다.
fn find(info: &Info, key: &sign::PublicKey) -> ResultType<Option<Manifest>> {
    let raw = fetch(&format!("{}{MANIFEST_FILE}", info.url), MAX_MANIFEST, |_| {})?;
    let manifest = open_manifest(&raw, key)?;
    // 예전 버전으로 되돌리는 공격을 막는다.
    Ok((manifest.build > info.build).then_some(manifest))
}

fn install(dir: &Path, info: &Info, key: &sign::PublicKey) -> ResultType<()> {
    let Some(manifest) = find(info, key)? else {
        bail!("이미 최신 버전입니다");
    };
    let total = manifest.size.max(1);
    let package = fetch(
        &format!("{}{}", info.url, manifest.package),
        manifest.size,
        |n| set_state("running", n * 90 / total, String::new()),
    )?;
    if package.len() as u64 != manifest.size || sha256(&package) != manifest.sha256 {
        bail!("받은 파일이 손상되었습니다. 다시 시도해 주세요");
    }
    let staging = dir.join(STAGING);
    let _ = std::fs::remove_dir_all(&staging);
    let result = stage(dir, &staging, &manifest, &package).and_then(|c| swap(dir, &staging, &c));
    let _ = std::fs::remove_dir_all(&staging);
    result
}

/// 바뀐 파일만 임시 폴더에 풀어 놓는다.
fn stage(
    dir: &Path,
    staging: &Path,
    manifest: &Manifest,
    package: &[u8],
) -> ResultType<Vec<PathBuf>> {
    let mut reader = zstd::Decoder::new(package)?;
    let mut changed = Vec::new();
    for f in &manifest.files {
        let mut data = Vec::new();
        reader.by_ref().take(f.size).read_to_end(&mut data)?;
        if data.len() as u64 != f.size || sha256(&data) != f.sha256 {
            bail!("업데이트 내용이 손상되었습니다: {}", f.path);
        }
        let path = safe_path(&f.path)?;
        if std::fs::read(dir.join(&path)).map_or(false, |old| old == data) {
            continue;
        }
        let to = staging.join(&path);
        if let Some(parent) = to.parent() {
            std::fs::create_dir_all(parent)?;
        }
        std::fs::write(to, data)?;
        changed.push(path);
    }
    Ok(changed)
}

fn old_path(path: &Path) -> PathBuf {
    let mut p = path.as_os_str().to_owned();
    p.push(OLD_SUFFIX);
    p.into()
}

/// 실행 중인 파일은 덮어쓸 수 없지만 이름은 바꿀 수 있다.
/// 하나라도 실패하면 모두 원래대로 돌린다.
fn swap(dir: &Path, staging: &Path, changed: &[PathBuf]) -> ResultType<()> {
    let mut done: Vec<(PathBuf, bool)> = Vec::new();
    let mut step = |path: &PathBuf| -> ResultType<()> {
        let to = dir.join(path);
        if let Some(parent) = to.parent() {
            std::fs::create_dir_all(parent)?;
        }
        let existed = to.exists();
        if existed {
            let old = old_path(&to);
            if old.exists() {
                std::fs::remove_file(&old)?;
            }
            std::fs::rename(&to, &old)?;
        }
        done.push((to.clone(), existed));
        std::fs::rename(staging.join(path), &to)?;
        Ok(())
    };
    let result = changed.iter().try_for_each(&mut step);
    if let Err(e) = result {
        for (to, existed) in done.iter().rev() {
            let _ = std::fs::remove_file(to);
            if *existed {
                if let Err(e) = std::fs::rename(old_path(to), to) {
                    log::error!("Failed to restore {}: {e}", to.display());
                }
            }
        }
        bail!("파일을 바꾸지 못해 원래대로 되돌렸습니다: {e}");
    }
    Ok(())
}

fn clean(dir: &Path) {
    let _ = std::fs::remove_dir_all(dir.join(STAGING));
    let mut dirs = vec![dir.to_path_buf()];
    while let Some(d) = dirs.pop() {
        for e in std::fs::read_dir(d).into_iter().flatten().flatten() {
            let path = e.path();
            match e.file_type() {
                Ok(t) if t.is_dir() => dirs.push(path),
                Ok(t) if t.is_file() && path.to_string_lossy().ends_with(OLD_SUFFIX) => {
                    let _ = std::fs::remove_file(path);
                }
                _ => {}
            }
        }
    }
}

fn public_key() -> ResultType<sign::PublicKey> {
    let raw = crate::decode64(PUBLIC_KEY)?;
    sign::PublicKey::from_slice(&raw).ok_or_else(|| anyhow!("bad update key"))
}

/// 화면에 보여 줄 확인 결과. 업데이트 주소가 없으면 빈 문자열.
pub fn check_json() -> String {
    if !hbb_common::config::is_outgoing_only() {
        return String::new();
    }
    let info = app_dir().map(|d| info_in(&d)).unwrap_or_default();
    if info.url.is_empty() {
        return String::new();
    }
    match public_key().and_then(|k| find(&info, &k)) {
        Ok(Some(m)) => {
            serde_json::json!({"current": info.build, "build": m.build, "notes": m.notes})
        }
        Ok(None) => serde_json::json!({"current": info.build}),
        Err(e) => {
            log::error!("Failed to check RemoteView update: {e}");
            serde_json::json!({"current": info.build, "error": e.to_string()})
        }
    }
    .to_string()
}

pub fn start() {
    if !hbb_common::config::is_outgoing_only() {
        return;
    }
    {
        let mut state = STATE.lock().unwrap();
        if state.phase == "running" || state.phase == "ready" {
            return;
        }
        *state = State {
            phase: "running",
            ..Default::default()
        };
    }
    std::thread::spawn(|| {
        let result = app_dir().and_then(|dir| install(&dir, &info_in(&dir), &public_key()?));
        match result {
            Ok(()) => set_state("ready", 100, String::new()),
            Err(e) => {
                log::error!("Failed to update RemoteView: {e}");
                set_state("error", 0, e.to_string());
            }
        }
    });
}

/// 새 파일로 다시 켠다. 교체가 끝난 뒤에만 동작한다.
#[cfg(windows)]
pub fn restart() {
    if STATE.lock().unwrap().phase != "ready" {
        return;
    }
    let spawned = std::env::current_exe().and_then(|exe| {
        std::process::Command::new(exe)
            .env(WAIT_PID, std::process::id().to_string())
            .spawn()
    });
    match spawned {
        // 원격 창이 여러 개여도 멈추지 않고 바로 끝낸다. 설정은 바뀔 때마다 저장돼 있다.
        Ok(_) => unsafe {
            winapi::um::processthreadsapi::TerminateProcess(
                winapi::um::processthreadsapi::GetCurrentProcess(),
                0,
            );
        },
        Err(e) => set_state("error", 0, format!("다시 켜지 못했습니다. 직접 켜 주세요: {e}")),
    }
}

/// 업데이트 뒤 켜진 경우 이전 프로그램이 끝나기를 기다리고 남은 파일을 지운다.
#[cfg(windows)]
pub fn finish_previous() {
    use winapi::um::{
        handleapi::CloseHandle, processthreadsapi::OpenProcess, synchapi::WaitForSingleObject,
        winnt::SYNCHRONIZE,
    };
    let Ok(pid) = std::env::var(WAIT_PID) else {
        return;
    };
    std::env::remove_var(WAIT_PID);
    if let Ok(pid) = pid.parse::<u32>() {
        unsafe {
            let h = OpenProcess(SYNCHRONIZE, 0, pid);
            if !h.is_null() {
                WaitForSingleObject(h, 15_000);
                CloseHandle(h);
            }
        }
    }
    if let Ok(dir) = app_dir() {
        clean(&dir);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    struct Temp(PathBuf);
    impl Temp {
        fn new(name: &str) -> Self {
            let p = std::env::temp_dir().join(format!("rv-up-{name}-{}", std::process::id()));
            let _ = std::fs::remove_dir_all(&p);
            std::fs::create_dir_all(&p).unwrap();
            Temp(p)
        }
        fn put(&self, name: &str, data: &str) {
            let p = self.0.join(name);
            std::fs::create_dir_all(p.parent().unwrap()).unwrap();
            std::fs::write(p, data).unwrap();
        }
        fn get(&self, name: &str) -> String {
            std::fs::read_to_string(self.0.join(name)).unwrap_or_default()
        }
    }
    impl Drop for Temp {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    fn release(
        build: u64,
        files: &[(&str, &str)],
        sk: &sign::SecretKey,
    ) -> (Vec<u8>, Vec<u8>) {
        let all: String = files.iter().map(|f| f.1).collect();
        let package = zstd::encode_all(all.as_bytes(), 3).unwrap();
        let manifest = serde_json::to_string(&Manifest {
            build,
            notes: String::new(),
            package: "p.zst".into(),
            size: package.len() as _,
            sha256: sha256(&package),
            files: files
                .iter()
                .map(|(p, d)| FileEntry {
                    path: p.to_string(),
                    size: d.len() as _,
                    sha256: sha256(d.as_bytes()),
                })
                .collect(),
        })
        .unwrap();
        let sig = sign::sign_detached(format!("{SIGN_PREFIX}{manifest}").as_bytes(), sk);
        let sig = crate::encode64(sig.as_ref());
        (
            serde_json::to_vec(&Signed { manifest, sig }).unwrap(),
            package,
        )
    }

    fn serve(manifest: Vec<u8>, package: Vec<u8>) -> String {
        let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}/", l.local_addr().unwrap());
        std::thread::spawn(move || {
            for mut s in l.incoming().flatten() {
                let mut buf = [0u8; 4096];
                let n = s.read(&mut buf).unwrap_or(0);
                let body = if String::from_utf8_lossy(&buf[..n]).contains("p.zst") {
                    &package
                } else {
                    &manifest
                };
                let _ = write!(
                    s,
                    "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                    body.len()
                );
                let _ = s.write_all(body);
            }
        });
        url
    }

    #[test]
    fn installs_only_newer_signed_updates() {
        let (pk, sk) = sign::gen_keypair();
        let (other, _) = sign::gen_keypair();
        let dir = Temp::new("ok");
        dir.put("a.dll", "old");
        dir.put("same.dll", "same");
        let files = [("a.dll", "new"), ("same.dll", "same"), ("data/b/c.txt", "c")];
        let (m, p) = release(5, &files, &sk);
        let mut info = Info {
            build: 5,
            url: serve(m, p),
        };
        // 같은 버전과 남의 서명은 거절한다.
        assert!(find(&info, &pk).unwrap().is_none());
        info.build = 4;
        assert!(install(&dir.0, &info, &other).is_err());
        assert_eq!(dir.get("a.dll"), "old");

        install(&dir.0, &info, &pk).unwrap();
        assert_eq!(dir.get("a.dll"), "new");
        assert_eq!(dir.get("data/b/c.txt"), "c");
        assert_eq!(dir.get("a.dll.rvold"), "old");
        assert!(!dir.0.join("same.dll.rvold").exists());
        clean(&dir.0);
        assert!(!dir.0.join("a.dll.rvold").exists());
        assert!(!dir.0.join(STAGING).exists());
    }

    #[test]
    fn rejects_tampered_package() {
        let (pk, sk) = sign::gen_keypair();
        let dir = Temp::new("bad");
        dir.put("a.dll", "old");
        let (m, mut p) = release(9, &[("a.dll", "new")], &sk);
        let last = p.len() - 1;
        p[last] ^= 1;
        let info = Info {
            build: 1,
            url: serve(m, p),
        };
        assert!(install(&dir.0, &info, &pk).is_err());
        assert_eq!(dir.get("a.dll"), "old");
    }

    #[test]
    fn failed_swap_restores_everything() {
        let dir = Temp::new("swap");
        dir.put("a", "old-a");
        dir.put("new/a", "new-a");
        // b 는 준비된 파일이 없어 실패한다.
        dir.put("b", "old-b");
        let changed = [PathBuf::from("a"), PathBuf::from("b")];
        assert!(swap(&dir.0, &dir.0.join("new"), &changed).is_err());
        assert_eq!((dir.get("a"), dir.get("b")), ("old-a".into(), "old-b".into()));
    }

    #[test]
    fn unsafe_paths_are_rejected() {
        for p in ["", "../a", "/a", "a//b", "C:/a", "a\\b", "a.", "game-pc.mode", "GAME-PC.MODE"] {
            assert!(safe_path(p).is_err(), "{p}");
        }
        assert!(safe_path("data/flutter_assets/사용법.md").is_ok());
        assert!(public_key().is_ok());
    }

    /// 배포 도구가 만든 진짜 꾸러미를 검사한다. RV_UPDATE_DIR 이 있을 때만 돈다.
    #[test]
    fn real_release_is_accepted() {
        let Ok(src) = std::env::var("RV_UPDATE_DIR") else {
            return;
        };
        let src = PathBuf::from(src);
        let m = open_manifest(&std::fs::read(src.join(MANIFEST_FILE)).unwrap(), &public_key().unwrap())
            .unwrap();
        let package = std::fs::read(src.join(&m.package)).unwrap();
        assert_eq!(sha256(&package), m.sha256);
        let dir = Temp::new("real");
        let staging = dir.0.join(STAGING);
        let changed = stage(&dir.0, &staging, &m, &package).unwrap();
        assert_eq!(changed.len(), m.files.len());
        swap(&dir.0, &staging, &changed).unwrap();
        assert_eq!(info_in(&dir.0).build, m.build);
    }
}
