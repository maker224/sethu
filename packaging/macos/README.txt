How to install Sethu on macOS
=============================

One step
--------
Double-click  "Install Sethu.command".
It copies Sethu to /Applications, removes the quarantine flag that
triggers the malware warning, and opens the app.

If macOS still shows "Apple could not verify Sethu is free of malware"
----------------------------------------------------------------------
That warning is expected for builds that are not Apple-notarized. It is
a gate, not a virus report. Two ways past it:

  1. System Settings → Privacy & Security
     Scroll to "Sethu was blocked from use…" → click "Open Anyway"
     → click "Open" (enter your password if asked). macOS remembers
     this choice — the warning will not come back for this app.

  2. Terminal:
     xattr -dr com.apple.quarantine /Applications/Sethu.app

Prefer dragging? You can also drag Sethu.app onto the Applications
folder shortcut yourself — but run the quarantine-clearing command
above once afterwards, or the warning appears on first launch.

Why the warning appears
-----------------------
The app is signed with an ad-hoc signature, not an Apple notarization.
It is safe to run locally; macOS just cannot verify it remotely. To
remove the warning for everyone, the app needs to be built with a paid
Apple Developer ID and submitted for notarization.
