#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::{SystemTime, UNIX_EPOCH};

use serde::Serialize;
use tauri::{WebviewUrl, WebviewWindowBuilder};

const INNO_SETUP: &[u8] = include_bytes!("../../../dist/Netfelix-Setup-0.1.0-win64.exe");

#[derive(Serialize)]
struct SetupStatus {
    version: &'static str,
    directory: String,
}

fn default_directory() -> Result<PathBuf, String> {
    let local = std::env::var_os("LOCALAPPDATA").ok_or("No se encontró LOCALAPPDATA")?;
    Ok(PathBuf::from(local).join("Programs").join("Netfelix"))
}

#[tauri::command]
fn status() -> Result<SetupStatus, String> {
    Ok(SetupStatus {
        version: "0.1.0",
        directory: default_directory()?.to_string_lossy().into_owned(),
    })
}

#[tauri::command]
fn pick_folder() -> Option<String> {
    rfd::FileDialog::new()
        .set_title("Elige la carpeta para Netfelix")
        .pick_folder()
        .map(|p| {
            let chosen = if p.file_name().is_some_and(|name| name.to_string_lossy().eq_ignore_ascii_case("Netfelix")) {
                p
            } else {
                p.join("Netfelix")
            };
            chosen.to_string_lossy().into_owned()
        })
}

fn install(directory: String, desktop: bool) -> Result<(), String> {
    let target = PathBuf::from(directory.trim());
    if !target.is_absolute() || target.as_os_str().is_empty() {
        return Err("Elige una carpeta absoluta válida.".into());
    }
    let stamp = SystemTime::now().duration_since(UNIX_EPOCH).map_err(|e| e.to_string())?.as_millis();
    let staging = std::env::temp_dir().join(format!("netfelix-setup-{}-{stamp}", std::process::id()));
    fs::create_dir_all(&staging).map_err(|e| format!("No se pudo preparar la instalación: {e}"))?;
    let setup = staging.join("netfelix-inno.exe");
    let result = (|| {
        fs::write(&setup, INNO_SETUP).map_err(|e| format!("No se pudo preparar el instalador: {e}"))?;
        let mut command = Command::new(&setup);
        command
            .arg("/VERYSILENT")
            .arg("/SUPPRESSMSGBOXES")
            .arg("/NORESTART")
            .arg("/SP-")
            .arg(format!("/DIR={}", target.display()));
        if desktop { command.arg("/TASKS=desktopicon"); }
        let status = command.status().map_err(|e| format!("No se pudo ejecutar la instalación: {e}"))?;
        if !status.success() {
            return Err(format!("La instalación se detuvo con el código {}.", status.code().unwrap_or(-1)));
        }
        if !target.join("netfelix.exe").is_file() {
            return Err("La instalación terminó, pero no se encontró Netfelix en la carpeta elegida.".into());
        }
        Ok(())
    })();
    let _ = fs::remove_dir_all(&staging);
    result
}

#[tauri::command]
async fn install_app(directory: String, desktop: bool) -> Result<(), String> {
    tauri::async_runtime::spawn_blocking(move || install(directory, desktop))
        .await
        .map_err(|e| format!("No se pudo completar la tarea: {e}"))?
}

#[tauri::command]
fn open_app(directory: String) -> Result<(), String> {
    let dir = Path::new(&directory);
    Command::new(dir.join("netfelix.exe"))
        .current_dir(dir)
        .spawn()
        .map(|_| ())
        .map_err(|e| format!("No se pudo abrir Netfelix: {e}"))
}

#[tauri::command]
fn minimize_window(window: tauri::WebviewWindow) -> Result<(), String> {
    window.minimize().map_err(|e| e.to_string())
}

#[tauri::command]
fn close_window(window: tauri::WebviewWindow) -> Result<(), String> {
    window.close().map_err(|e| e.to_string())
}

fn main() {
    tauri::Builder::default()
        .setup(|app| {
            WebviewWindowBuilder::new(app, "main", WebviewUrl::default())
                .title("Instalar Netfelix")
                .inner_size(960.0, 620.0)
                .resizable(false)
                .maximizable(false)
                .decorations(false)
                .center()
                .background_color(tauri::window::Color(19, 11, 16, 255))
                .build()?;
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![status, pick_folder, install_app, open_app, minimize_window, close_window])
        .run(tauri::generate_context!())
        .expect("No se pudo abrir el instalador de Netfelix");
}
