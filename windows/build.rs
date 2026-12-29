fn main() {
    println!("cargo:rerun-if-changed=resources/Ulm.ico");
    let target_os = std::env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    if target_os != "windows" {
        return;
    }
    let mut res = winresource::WindowsResource::new();
    res.set_icon("resources/Ulm.ico");
    res.set("ProductName", "Ulm");
    res.set("FileDescription", "Ulm compact player");
    res.set("OriginalFilename", "Ulm.exe");
    res.set("LegalCopyright", "Copyright (c) 2026 Eli Brumbaugh");
    res.compile()
        .expect("compile Ulm.exe icon resource with windres");
}
