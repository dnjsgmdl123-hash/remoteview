//! RemoteView 역할 고정.
//!
//! 같은 실행 파일을 두 역할로 쓴다.
//! * 관제(내 PC): 나가는 연결 전용. 서버에 등록하지 않고 접속 대기도 하지 않는다.
//! * 게임 PC(임대 PC): 들어오는 연결 전용. 다른 PC 로 접속할 수 없다.
//!
//! 표시 파일이 없거나 읽을 수 없으면 항상 관제 역할이다. 실수로 내 PC 가 열리는 일이 없어야 한다.

use base::config::keys;
use hbb_common::config;
use std::path::Path;

pub const HOST_MARKER: &str = "game-pc.mode";
pub const VIEWER_NAME: &str = "RemoteView";
pub const HOST_NAME: &str = "RemoteViewHost";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Role {
    Viewer,
    Host,
}

pub fn role_in(dir: Option<&Path>) -> Role {
    match dir {
        Some(dir) if dir.join(HOST_MARKER).is_file() => Role::Host,
        _ => Role::Viewer,
    }
}

/// 게임 PC 에서 사용자가 바꿀 수 없게 고정하는 값. 화면 보기와 조종만 남긴다.
const HOST_LOCKED: &[(&str, &str)] = &[
    // "full" 이면 아래 항목별 차단이 무시되므로 항목별 설정으로 고정한다.
    (keys::OPTION_ACCESS_MODE, "custom"),
    (keys::OPTION_ENABLE_KEYBOARD, "Y"),
    (keys::OPTION_ENABLE_AUDIO, "Y"),
    (keys::OPTION_ENABLE_CLIPBOARD, "N"),
    (keys::OPTION_ENABLE_FILE_TRANSFER, "N"),
    (keys::OPTION_ENABLE_CAMERA, "N"),
    (keys::OPTION_ENABLE_TERMINAL, "N"),
    (keys::OPTION_ENABLE_TUNNEL, "N"),
    (keys::OPTION_ENABLE_REMOTE_PRINTER, "N"),
    (keys::OPTION_ALLOW_REMOTE_CONFIG_MODIFICATION, "N"),
    (keys::OPTION_DIRECT_SERVER, "N"),
    (keys::OPTION_ENABLE_LAN_DISCOVERY, "N"),
    (keys::OPTION_ALLOW_AUTO_UPDATE, "N"),
    // 임시 번호가 아니라 직접 정한 비밀번호로만 접속한다.
    (keys::OPTION_VERIFICATION_METHOD, "use-permanent-password"),
    (keys::OPTION_APPROVE_MODE, "password"),
];

const VIEWER_LOCKED: &[(&str, &str)] = &[
    (keys::OPTION_DIRECT_SERVER, "N"),
    (keys::OPTION_ENABLE_LAN_DISCOVERY, "N"),
    (keys::OPTION_ALLOW_AUTO_UPDATE, "N"),
];

const VIEWER_BUILTIN: &[(&str, &str)] = &[
    (keys::OPTION_HIDE_TOOLBAR_SWITCH_SIDES, "Y"),
    (keys::OPTION_HIDE_TOOLBAR_VIEW_CAMERA, "Y"),
    (keys::OPTION_HIDE_TOOLBAR_TERMINAL, "Y"),
    (keys::OPTION_HIDE_TOOLBAR_TCP_TUNNELING, "Y"),
    (keys::OPTION_HIDE_TOOLBAR_VOICE_CALL, "Y"),
];

fn put(map: &std::sync::RwLock<std::collections::HashMap<String, String>>, kv: &[(&str, &str)]) {
    let mut map = map.write().unwrap();
    for (k, v) in kv {
        map.insert((*k).to_owned(), (*v).to_owned());
    }
}

fn apply(role: Role) {
    let (name, conn_type) = match role {
        Role::Viewer => (VIEWER_NAME, "outgoing"),
        Role::Host => (HOST_NAME, "incoming"),
    };
    *config::APP_NAME.write().unwrap() = name.to_owned();
    put(&config::HARD_SETTINGS, &[("conn-type", conn_type)]);
    // 버튼과 카드가 밝은 재질이라 밝은 테마를 기본으로 한다. 설정에서 바꿀 수 있다.
    put(&config::DEFAULT_LOCAL_SETTINGS, &[("theme", "light")]);
    match role {
        Role::Host => {
            // 접속을 받는 쪽은 로그인할 필요가 없다.
            put(&config::HARD_SETTINGS, &[("disable-account", "Y")]);
            put(&config::OVERWRITE_SETTINGS, HOST_LOCKED);
            #[cfg(not(any(target_os = "android", target_os = "ios")))]
            crate::remoteview_keep::load();
        }
        Role::Viewer => {
            // 서비스로 설치할 이유가 없다.
            put(&config::HARD_SETTINGS, &[("disable-installation", "Y")]);
            // 공용 서버는 접속하는 쪽의 로그인을 요구하므로 계정 메뉴는 남기고, 안 쓰는 탭만 숨긴다.
            put(&config::HARD_SETTINGS, &[("disable-ab", "Y")]);
            put(
                &config::OVERWRITE_LOCAL_SETTINGS,
                &[(keys::OPTION_DISABLE_GROUP_PANEL, "Y")],
            );
            put(&config::OVERWRITE_SETTINGS, VIEWER_LOCKED);
            put(&config::BUILTIN_SETTINGS, VIEWER_BUILTIN);
            // 화면을 창 크기에 맞춰야 분할 화면에서 잘리지 않는다.
            put(
                &config::DEFAULT_DISPLAY_SETTINGS,
                &[
                    (keys::OPTION_VIEW_STYLE, "adaptive"),
                    (keys::OPTION_COLLAPSE_TOOLBAR, "Y"),
                    // 여러 대의 소리가 겹치지 않게 꺼 둔다. 필요한 PC 만 메뉴에서 켠다.
                    (keys::OPTION_DISABLE_AUDIO, "Y"),
                ],
            );
        }
    }
}

pub fn init() {
    // 휴대폰은 언제나 관제 전용이다. 표시 파일로도 바꿀 수 없다.
    #[cfg(any(target_os = "android", target_os = "ios"))]
    apply(Role::Viewer);
    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    init_from_exe();
}

#[cfg(not(any(target_os = "android", target_os = "ios")))]
fn init_from_exe() {
    let exe = std::env::current_exe().ok();
    apply(role_in(exe.as_deref().and_then(Path::parent)));
}

/// 관제 역할에서는 게임 PC 와 클립보드를 어느 방향으로도 주고받지 않는다.
#[inline]
pub fn clipboard_blocked() -> bool {
    config::is_outgoing_only()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn role_defaults_to_viewer() {
        assert_eq!(role_in(None), Role::Viewer);
        let dir = std::env::temp_dir().join(format!("rv-role-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        assert_eq!(role_in(Some(&dir)), Role::Viewer);
        // 같은 이름의 폴더는 표시로 치지 않는다.
        std::fs::create_dir(dir.join(HOST_MARKER)).unwrap();
        assert_eq!(role_in(Some(&dir)), Role::Viewer);
        std::fs::remove_dir(dir.join(HOST_MARKER)).unwrap();
        std::fs::write(dir.join(HOST_MARKER), "").unwrap();
        assert_eq!(role_in(Some(&dir)), Role::Host);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn host_locks_everything_but_view_and_control() {
        let get = |k: &str| HOST_LOCKED.iter().find(|x| x.0 == k).map(|x| x.1);
        for k in [
            keys::OPTION_ENABLE_CLIPBOARD,
            keys::OPTION_ENABLE_FILE_TRANSFER,
            keys::OPTION_ENABLE_TERMINAL,
            keys::OPTION_ENABLE_TUNNEL,
            keys::OPTION_ENABLE_CAMERA,
            keys::OPTION_DIRECT_SERVER,
        ] {
            assert_eq!(get(k), Some("N"), "{k}");
        }
        assert_ne!(get(keys::OPTION_ACCESS_MODE), Some("full"));
    }
}
