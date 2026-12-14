use std::sync::{Arc, LazyLock};

use gpui::{Image, ImageFormat};

static MARK: LazyLock<Arc<Image>> = LazyLock::new(|| {
    Arc::new(Image::from_bytes(
        ImageFormat::Png,
        include_bytes!("../../../assets/icons/new/window.png").to_vec(),
    ))
});

/// The app mark drawn in the sidebar.
pub fn mark() -> Arc<Image> {
    MARK.clone()
}

/// A bare `cargo run` binary has no bundle, so the Dock would show a generic executable.
#[cfg(target_os = "macos")]
pub fn install_dock_icon() {
    use objc2::{AnyThread, MainThreadMarker};
    use objc2_app_kit::{NSApplication, NSImage};
    use objc2_foundation::NSData;

    let bundled = std::env::current_exe()
        .is_ok_and(|path| path.to_string_lossy().contains(".app/Contents/MacOS/"));
    let Some(main_thread) = MainThreadMarker::new() else {
        return;
    };
    if bundled {
        return;
    }
    let data = NSData::with_bytes(include_bytes!(
        "../../../macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_1024.png"
    ));
    if let Some(image) = NSImage::initWithData(NSImage::alloc(), &data) {
        // SAFETY: called on the main thread with a live image.
        unsafe {
            NSApplication::sharedApplication(main_thread).setApplicationIconImage(Some(&image))
        };
    }
}

#[cfg(not(target_os = "macos"))]
pub fn install_dock_icon() {}
