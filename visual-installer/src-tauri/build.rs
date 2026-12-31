fn main() {
    println!("cargo:rerun-if-changed=../../dist/Netfelix-Setup-0.1.0-win64.exe");
    tauri_build::build();
}
