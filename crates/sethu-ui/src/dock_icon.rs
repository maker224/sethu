//! Give the raw binary a dock icon on macOS (outside an .app bundle the
//! icon comes from the bundle; here we hand it to AppKit ourselves).

#[cfg(target_os = "macos")]
pub fn apply_dock_icon() {
    use objc2::AnyThread;
    use objc2_app_kit::{NSApplication, NSImage};
    use objc2_foundation::{NSData, MainThreadMarker};

    const ICON: &[u8] = include_bytes!("../../../assets/macos/Sethu.icns");

    let Some(mtm) = MainThreadMarker::new() else {
        return;
    };
    let data = NSData::with_bytes(ICON);
    let Some(image) = NSImage::initWithData(NSImage::alloc(), &data) else {
        eprintln!("sethu: dock icon could not be decoded");
        return;
    };
    unsafe {
        NSApplication::sharedApplication(mtm).setApplicationIconImage(Some(&image));
    }
}

#[cfg(not(target_os = "macos"))]
pub fn apply_dock_icon() {}
