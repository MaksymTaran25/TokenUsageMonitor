// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import Foundation

/// The step that puts a downloaded version in place of the installed app. It runs in a
/// separate shell process, because the app has to quit before it can be replaced.
///
/// The new app replaces the old bundle; it is not copied into it. Copying into it would
/// leave behind every file the new version no longer has, and one stray file is enough
/// to invalidate the bundle's code signature. The new copy is staged next to the old
/// app first, so the swap itself is two renames, and anything that goes wrong before
/// them leaves the installed app untouched.
enum UpdateInstaller {

    /// $1 the new app on the disk image, $2 the folder the app is installed in,
    /// $3 the disk image's mount point, $4 the installed app.
    static let script = """
        sleep 1.5
        STAGED="$2/.TokenUsageMonitor.new"
        RETIRED="$2/.TokenUsageMonitor.old"
        /bin/rm -rf "$STAGED" "$RETIRED"
        if /bin/cp -R "$1" "$STAGED" && /bin/mv "$4" "$RETIRED" && /bin/mv "$STAGED" "$4"; then
            /bin/rm -rf "$RETIRED"
            /usr/bin/hdiutil detach "$3" -quiet 2>/dev/null
            /usr/bin/open "$4"
        else
            # Put the old app back if it was already moved aside. Then leave the disk image
            # mounted and show it, so the new version can still be dragged over by hand.
            [ -e "$4" ] || /bin/mv "$RETIRED" "$4" 2>/dev/null
            /bin/rm -rf "$STAGED"
            /usr/bin/open "$3"
        fi
        """

    /// Arguments for `/bin/bash`. Paths travel as arguments and are never pasted into
    /// the script text, so no path can be read as shell syntax.
    static func bashArguments(newApp: String, mountPoint: String, installedApp: String) -> [String] {
        let installFolder = URL(fileURLWithPath: installedApp).deletingLastPathComponent().path
        return ["-c", script,
                "update",        // $0, the name bash reports the script under
                newApp,          // $1
                installFolder,   // $2
                mountPoint,      // $3
                installedApp]    // $4
    }
}
