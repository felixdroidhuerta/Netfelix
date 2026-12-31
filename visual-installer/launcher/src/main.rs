#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::fs;
use std::path::Path;
use std::process::Command;
use std::time::Duration;

const INSTALLER: &[u8] = include_bytes!("../payload/netfelix-visual-setup.exe");

fn alert(message: &str) {
    use windows_sys::Win32::UI::WindowsAndMessaging::{MessageBoxW, MB_ICONERROR, MB_OK};
    let wide = |s: &str| s.encode_utf16().chain([0]).collect::<Vec<_>>();
    unsafe { MessageBoxW(std::ptr::null_mut(), wide(message).as_ptr(), wide("Netfelix").as_ptr(), MB_ICONERROR | MB_OK); }
}

fn cleanup(path: &Path) {
    for _ in 0..15 {
        if fs::remove_dir_all(path).is_ok() || !path.exists() { return; }
        std::thread::sleep(Duration::from_millis(300));
    }
}

fn run() -> Result<i32, String> {
    let folder = std::env::temp_dir().join(format!("netfelix-visual-{}", std::process::id()));
    fs::create_dir_all(&folder).map_err(|e| e.to_string())?;
    let result = (|| {
        fs::write(folder.join("netfelix-visual-setup.exe"), INSTALLER).map_err(|e| e.to_string())?;
        let status = Command::new(folder.join("netfelix-visual-setup.exe"))
            .current_dir(&folder)
            .status()
            .map_err(|e| e.to_string())?;
        Ok(status.code().unwrap_or(1))
    })();
    cleanup(&folder);
    result
}

fn main() {
    match run() {
        Ok(code) => std::process::exit(code),
        Err(error) => { alert(&format!("No se pudo abrir el instalador: {error}")); std::process::exit(1); }
    }
}
