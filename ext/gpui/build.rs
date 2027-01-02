fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    #[cfg(windows)]
    {
        println!("cargo:rerun-if-changed=windows/gpui_native.rc");
        println!("cargo:rerun-if-changed=windows/gpui_native.manifest");
        embed_resource::compile_for_everything("windows/gpui_native.rc", embed_resource::NONE)
            .manifest_required()
            .expect("the library needs its manifest to load");
    }
}
