How to install Sethu on macOS
=============================

Option 1 (one click)
--------------------
1. Drag `Sethu.app` onto the `Applications` folder shortcut.
2. Double-click `Install Sethu.command`.
3. If macOS asks, click Open.

Option 2 (terminal)
-------------------
xattr -dr com.apple.quarantine /Applications/Sethu.app
open /Applications/Sethu.app

Why the warning appears
-----------------------
The app is signed with an ad-hoc signature, not an Apple notarization. It is
safe to run locally; macOS just cannot verify it remotely. To remove the
warning for everyone, the app needs to be built with a paid Apple Developer ID
and submitted for notarization.
