fn main() {
    let mut res = winres::WindowsResource::new();
    res.set_icon("../../windows/runner/resources/app_icon.ico");
    res.set("ProductName", "Netfelix");
    res.set("FileDescription", "Instalador visual de Netfelix");
    res.compile().expect("No se pudo añadir el icono del instalador");
}
