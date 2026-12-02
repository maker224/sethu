fn main() {
    // Embed the Sethu icon (and a default manifest) into the Windows binary.
    // Note: build scripts run with the crate directory as the working dir.
    #[cfg(target_os = "windows")]
    {
        println!("cargo:rerun-if-changed=../../assets/windows/sethu.ico");
        let mut res = winresource::WindowsResource::new();
        res.set_icon("../../assets/windows/sethu.ico");
        res.compile().expect("failed to compile Windows resources");
    }
}
