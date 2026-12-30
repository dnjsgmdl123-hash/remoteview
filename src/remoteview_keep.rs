//! 임대 PC 의 비밀번호와 신원 키를 설치 폴더에도 보관한다.
//!
//! 사용자 설정 폴더만 지워지거나 되돌아가는 PC 가 있어, 그대로 두면 비밀번호가 사라지고
//! 신원 키도 새로 만들어진다. 비밀번호 원문은 저장하지 않는다.

use hbb_common::{
    config::{self, Config},
    log,
    sodiumoxide::base64,
    toml, ResultType,
};
use serde_derive::{Deserialize, Serialize};
use std::{
    io::Write,
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicBool, Ordering},
        Mutex, Once,
    },
    time::Duration,
};

pub const KEEP_FILE: &str = "host-identity.json";
const CHECK_INTERVAL: Duration = Duration::from_secs(30);

static RESTORED: AtomicBool = AtomicBool::new(false);
static LOCK: Mutex<()> = Mutex::new(());

#[derive(Debug, Default, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
struct Keep {
    /// 비밀번호를 소금과 함께 해시한 값
    password: String,
    salt: String,
    /// 설정 파일 전체(ID, 신원 키 포함)
    config: String,
}

fn keep_path() -> Option<PathBuf> {
    Some(std::env::current_exe().ok()?.parent()?.join(KEEP_FILE))
}

fn read_keep(path: &Path) -> Option<Keep> {
    let keep: Keep = serde_json::from_str(&std::fs::read_to_string(path).ok()?).ok()?;
    (!keep.salt.is_empty()
        && config::preset_permanent_password_storage_is_usable_for_auth(&keep.password, &keep.salt)
        && has_key_pair(&keep.config))
    .then_some(keep)
}

/// 쓰는 도중 꺼져도 이전 파일이 남도록 다른 이름으로 쓴 뒤 바꾼다.
///
/// `private` 이면 내용을 쓰기 전에 관리자와 시스템만 읽을 수 있게 잠근다.
fn write_file(path: &Path, text: &str, private: bool) -> ResultType<()> {
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir)?;
    }
    let tmp = path.with_extension(format!("tmp{}", std::process::id()));
    let mut file = std::fs::File::create(&tmp)?;
    if private {
        if let Err(err) = admins_only(&tmp) {
            drop(file);
            std::fs::remove_file(&tmp).ok();
            return Err(err);
        }
    }
    file.write_all(text.as_bytes())?;
    file.sync_all()?;
    drop(file);
    std::fs::rename(&tmp, path)?;
    Ok(())
}

/// 설치 폴더는 모든 사용자가 읽을 수 있어, 신원 키가 든 파일은 따로 잠근다.
#[cfg(windows)]
fn admins_only(path: &Path) -> ResultType<()> {
    use std::os::windows::process::CommandExt;
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    let root = std::env::var("SystemRoot").unwrap_or_else(|_| "C:\\Windows".to_owned());
    let status = std::process::Command::new(Path::new(&root).join("System32").join("icacls.exe"))
        .arg(path)
        .args(["/inheritance:r", "/grant:r", "*S-1-5-18:F", "*S-1-5-32-544:F"])
        .creation_flags(CREATE_NO_WINDOW)
        .stdout(std::process::Stdio::null())
        .status()?;
    if !status.success() {
        hbb_common::bail!("icacls failed: {status}");
    }
    Ok(())
}

#[cfg(not(windows))]
fn admins_only(path: &Path) -> ResultType<()> {
    use std::os::unix::fs::PermissionsExt;
    std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o600))?;
    Ok(())
}

fn has_key_pair(text: &str) -> bool {
    toml::from_str::<toml::Value>(text)
        .ok()
        .and_then(|v| {
            let secret = v.get("key_pair")?.as_array()?.first()?.as_array()?.len();
            Some(secret > 0)
        })
        .unwrap_or(false)
}

/// 설정 파일이 없거나 깨졌거나 신원 키가 없을 때만 되살린다.
fn restore_config(keep: &Keep, file: &Path) -> ResultType<bool> {
    if has_key_pair(&std::fs::read_to_string(file).unwrap_or_default()) {
        return Ok(false);
    }
    write_file(file, &keep.config, false)?;
    Ok(true)
}

/// 암호화된 비밀번호를 풀 수 없으면(PC 고유값이 바뀐 경우) 비워서 보관한 것을 쓰게 한다.
/// 그대로 두면 설정을 읽을 때 평문으로 오해되어 엉뚱한 비밀번호가 된다.
fn drop_unreadable_password(file: &Path) -> ResultType<bool> {
    // 01 + base64(형식 1 + nonce 24 + 인증 16 + 해시 문자열 46)
    const ENCRYPTED_LEN: usize = 118;
    let mut value: toml::Value = toml::from_str(&std::fs::read_to_string(file)?)?;
    let password = value.get("password").and_then(|v| v.as_str()).unwrap_or("");
    if password.len() < ENCRYPTED_LEN
        || !password.starts_with("01")
        || config::decode_permanent_password_h1_from_storage(password).is_some()
    {
        return Ok(false);
    }
    if let Some(table) = value.as_table_mut() {
        table.insert("password".to_owned(), String::new().into());
    }
    write_file(file, &toml::to_string(&value)?, false)?;
    Ok(true)
}

fn encode_h1(h1: &[u8]) -> String {
    "00".to_owned() + &base64::encode(h1, base64::Variant::Original)
}

fn use_as_fallback(keep: &Keep) {
    let mut hard = config::HARD_SETTINGS.write().unwrap();
    hard.insert("password".to_owned(), keep.password.clone());
    hard.insert("salt".to_owned(), keep.salt.clone());
}

/// 설정을 처음 읽기 전에 불러야 한다.
pub fn load() {
    let Some(keep) = keep_path().and_then(|p| read_keep(&p)) else {
        return;
    };
    use_as_fallback(&keep);
    let file = Config::file();
    let restored = restore_config(&keep, &file).unwrap_or(false);
    let dropped = drop_unreadable_password(&file).unwrap_or(false);
    RESTORED.store(restored || dropped, Ordering::SeqCst);
}

fn save() -> ResultType<()> {
    let _lock = LOCK.lock().unwrap();
    let Some(path) = keep_path() else {
        return Ok(());
    };
    let (storage, salt) = Config::get_local_permanent_password_storage_and_salt();
    if salt.is_empty() {
        return Ok(());
    }
    let Some(h1) = config::decode_permanent_password_h1_from_storage(&storage) else {
        return Ok(());
    };
    let keep = Keep {
        password: encode_h1(&h1),
        salt,
        config: std::fs::read_to_string(Config::file())?,
    };
    if !has_key_pair(&keep.config) || read_keep(&path).as_ref() == Some(&keep) {
        return Ok(());
    }
    write_file(
        &path,
        &serde_json::to_string_pretty(&keep)?,
        crate::platform::is_root(),
    )?;
    use_as_fallback(&keep);
    log::info!("Host identity saved");
    Ok(())
}

fn forget() {
    let _lock = LOCK.lock().unwrap();
    if let Some(path) = keep_path() {
        std::fs::remove_file(path).ok();
    }
    let mut hard = config::HARD_SETTINGS.write().unwrap();
    hard.remove("password");
    hard.remove("salt");
}

/// 사용자가 비밀번호를 정하거나 지운 직후.
pub fn password_changed(value: &str) {
    if !config::is_incoming_only() {
        return;
    }
    if value.is_empty() {
        forget();
    } else if let Err(err) = save() {
        log::error!("Failed to save host identity: {err}");
    }
}

/// 접속을 받는 프로세스에서 한 번 부른다.
pub fn watch() {
    static ONCE: Once = Once::new();
    if !config::is_incoming_only() {
        return;
    }
    ONCE.call_once(|| {
        if RESTORED.load(Ordering::SeqCst) {
            log::warn!("Host settings were missing and have been restored");
        }
        std::thread::spawn(|| loop {
            if let Err(err) = save() {
                log::error!("Failed to save host identity: {err}");
            }
            std::thread::sleep(CHECK_INTERVAL);
        });
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    const CONFIG: &str = "enc_id = 'x'\nsalt = 's'\nkey_pair = [[1, 2], [3]]\n";

    fn keep() -> Keep {
        Keep {
            password: encode_h1(&config::compute_permanent_password_h1("Test-pass-1", "s")),
            salt: "s".into(),
            config: CONFIG.into(),
        }
    }

    fn dir(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("rv-keep-{name}-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn kept_password_is_accepted_as_fallback() {
        let k = keep();
        assert!(!k.password.contains("Test-pass-1"));
        assert_eq!(
            config::decode_preset_password_h1_from_storage(&k.password),
            Some(config::compute_permanent_password_h1("Test-pass-1", "s"))
        );
    }

    #[test]
    fn restores_only_lost_config() {
        let d = dir("restore");
        let f = d.join("sub").join("a.toml");
        // 없음, 빈 파일(강제 종료), 깨진 파일, 키가 빈 새 설정
        assert!(restore_config(&keep(), &f).unwrap());
        for lost in ["", "\0\0\0\0", "enc_id = 'new'\nkey_pair = [[], []]\n"] {
            std::fs::write(&f, lost).unwrap();
            assert!(restore_config(&keep(), &f).unwrap(), "{lost:?}");
            assert_eq!(std::fs::read_to_string(&f).unwrap(), CONFIG);
        }
        // 멀쩡한 설정은 건드리지 않는다.
        let other = "key_pair = [[9], [9]]\n";
        std::fs::write(&f, other).unwrap();
        assert!(!restore_config(&keep(), &f).unwrap());
        assert_eq!(std::fs::read_to_string(&f).unwrap(), other);
        std::fs::remove_dir_all(&d).unwrap();
    }

    #[cfg(windows)]
    #[test]
    fn private_file_is_closed_to_other_users() {
        let d = dir("acl");
        let f = d.join(KEEP_FILE);
        write_file(&f, "x", true).unwrap();
        write_file(&f, "y", true).unwrap();
        let out = std::process::Command::new("icacls").arg(&f).output().unwrap();
        let out = String::from_utf8_lossy(&out.stdout);
        assert_eq!(out.matches(":(F)").count(), 2, "{out}");
        assert!(!out.contains("(I)"), "{out}");
        std::fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn broken_keep_file_is_ignored() {
        let d = dir("read");
        let f = d.join(KEEP_FILE);
        assert_eq!(read_keep(&f), None);
        std::fs::write(&f, "{}").unwrap();
        assert_eq!(read_keep(&f), None);
        write_file(&f, &serde_json::to_string(&keep()).unwrap(), false).unwrap();
        assert_eq!(read_keep(&f), Some(keep()));
        write_file(&f, &serde_json::to_string(&keep()).unwrap(), false).unwrap();
        assert_eq!(std::fs::read_dir(&d).unwrap().count(), 1);
        std::fs::remove_dir_all(&d).unwrap();
    }
}
