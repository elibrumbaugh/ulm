fn main() {
    let crate_dir = std::env::var("CARGO_MANIFEST_DIR").expect("CARGO_MANIFEST_DIR");
    let out = std::path::Path::new(&crate_dir).join("include");
    std::fs::create_dir_all(&out).expect("create include dir");
    cbindgen::Builder::new()
        .with_crate(&crate_dir)
        .with_language(cbindgen::Language::C)
        .with_include_guard("ULM_H")
        .with_pragma_once(true)
        .with_documentation(true)
        .generate()
        .expect("cbindgen failed to generate ulm.h")
        .write_to_file(out.join("ulm.h"));
}
