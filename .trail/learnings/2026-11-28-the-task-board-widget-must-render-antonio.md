---
title: The task board widget must render every status the Mac sends
author: Antonio
date: 2026-11-28
branch: feat/agent-dashboard
cost: { minutes: 56, tokens: 328825 }
id: l-5d366f5e
scope: repo
status: active
src: agent
touches:
  - web/display/index.html
  - web/display/agents.css
  - web/display/board.css
  - web/display/style.css
  - docs/agent-desk.md
  - web/manager/index.html
  - web/display/app.js
  - web/display/board.js
  - tests/test-task-board.cjs
  - web/display/agents.js
---

## Decided
Render a tab (or fold into To do) for every status that survives the Mac's filter. The tablet's `groups` list builds tabs for doing, review, blocked and todo only, so a card whose status buckets to `next` or `postponed` is sent by the Mac and then shown nowhere. The panel looks empty of it while the board holds it.
Sign every tablet build with `android/signing/matchbox-debug.jks`, committed along with its password in `android/app/build.gradle`. The app is a sideloaded kiosk shell with no secrets and the repo is private, and a shared key is the only thing that lets a new APK replace the installed one instead of failing with INSTALL_FAILED_UPDATE_INCOMPATIBLE. The README says plainly not to rotate it casually.
Treat the Amazon launcher, Special Offers, Appstore and Customer Support as unremovable on Fire OS 7.3.3.1, and keep the display app in the foreground so none of them surface. The app already declares the Android home role, which works on stock Android tablets but cannot take effect here.
Stop trying to remove `com.amazon.kindle.kso` (Special Offers) without root on this tablet. The protection is applied to the caller, so every route ends the same way, and the display's HomeGuard service is what keeps the offers out of sight.
After a successful `adb install -r`, the Mac enables the HomeGuard accessibility service itself (appending to whatever list the tablet already has) and grants SYSTEM_ALERT_WINDOW. Anyone reinstalling, or setting up a fresh tablet, gets the Home behaviour with no manual adb.
Call `KeyguardManager.requestDismissKeyguard` from `onResume` when the keyguard is up. Fire OS draws its offers lock screen above an activity that only declares `showWhenLocked`, so after a reboot the dashboard was resumed and running but invisible behind the ad; the Mac had been papering over it with `wm dismiss-keyguard` on wake.

## Tried and ruled out
- Assuming the Mac's active filter is the only place cards disappear. It drops only done and deployed; every other status reaches the tablet payload.
- Trusting the footnote's "N tasks" total as the visible count. It counts done and deployed too, so it runs far ahead of the sum of the tabs.
- Leaving AGP's default per-machine debug keystore in place. `scripts/build.sh` bundles whatever `assembleDebug` produced, so the APK served for tablet updates was signed by whichever machine built it; on a different Mac `adb install -r` fails outright.
- Reading the key from a gitignored properties file with a fallback. It silently falls back to the machine key when the file is missing, which is the same failure again, just harder to notice.
- Restoring app data by hand after the move. The tablet only stores `lastBase`, and it rediscovers the Mac over USB or Bonjour, so one uninstall is the whole cost.
- `pm disable-user`, `pm uninstall --user 0`, `am force-stop` and `pm suspend` on `com.amazon.firelauncher`, `com.amazon.kindle.kso`, `com.amazon.venezia` and `com.amazon.csapp`. All four answer `SecurityException: ... protected package`, and suspend additionally lacks SUSPEND_APPS for shell, so a debloat list copied from older Fire OS stops here.
- `pm set-home-activity com.plinth.display/.MainActivity` as a way past the launcher. It prints Success and changes nothing; Home still resolves to `com.amazon.firelauncher/.Launcher`.
- Assuming the packages without a visible app icon are ads. Pulling labels shows `com.amazon.adep` is Amazon Security and `com.amazon.imp` is Identity Mobile Platform — disabling either breaks the device. Only `com.amazon.kindle.kso` is Special Offers; `com.amazon.hybridadidservice` is the ad ID service and does disable cleanly.
- `IPackageManager.deletePackageAsUser` called directly over Binder from `app_process` as the shell user, the fallback debloat tools use for "only root can delete system app for a particular user". Built against the public SDK with reflection, a real `IPackageDeleteObserver` callback wired through `Binder.onTransact`, and the 5-argument overload `(String, int versionCode, observer, int userId, int flags)`. It returns `code=-1`, `DELETE_FAILED_INTERNAL_ERROR`, and the package stays installed. `framework.jar` on Android 9 is a 183-byte stub, so it cannot be used as a compile classpath; the public android.jar plus reflection is the workable route.
- Hoping a third-party debloater (Bingblop ADB-Root-Toolbox) would be different: it is an app that drives an existing adb/Shizuku/root channel, does not root anything, and sends the same calls as the shell user.
- Assuming `Install App on Tablet` worked from this custom bundle. It never did: `scripts/build-agent-dashboard.sh` copied the binary, web assets and tools but no APK, so installApp reported "Tablet APK not bundled with this build" and fired nothing. The script now runs gradlew and copies `MatchboxDashboard.apk` into Resources, the way `scripts/build.sh` does.
- Letting the script inherit `JAVA_HOME`. The default here is JDK 27, and AGP 8.2 fails on android-34's `JdkImageTransform` jlink step with it. The script now prefers a JDK 17–21 (`JAVA_HOME_17`, the Homebrew 17, then Android Studio's `jbr-21`), overriding an inherited value on purpose.
- Relying on `android:showWhenLocked` plus `setShowWhenLocked(true)`, which is enough on stock Android and was already in place. The resumed activity sat behind the offers screen anyway.
- Assuming the app had not started. `dumpsys activity` showed it resumed with a fresh process, so the fix belonged in the activity, not in the boot receiver.

## Watch out
When a card is missing from the tablet, it is one of three things: not on the NAS board, bucketed done/deployed on the Mac, or in a status with no tab. Check which before touching the data source.

In the code: TaskBoard.swift bucket() maps merged/complete/completed to done, deferred/paused to postponed, backlog to todo, ready to next; TaskBoard.swift build filters out done and deployed. web/display/board.js groups defines the four tabs, while labels already names next and postponed.
An already-installed tablet signed by another key needs one uninstall to converge — there is no in-place path across certificates. Prove a later build with `adb install -r` and check `lastBase` still has the same hash; it survives because the app rewrites it on reconnect, not because the installer keeps it.

In the code: android/app/build.gradle signingConfigs.debug and buildTypes.debug; android/signing/matchbox-debug.jks; scripts/build.sh line 18 builds and line 20 bundles app-debug.apk as MatchboxDashboard.apk; README.md "The tablet app is signed with ...".
The sponsored "Discover" row is drawn by the launcher, not by an installable app, so no app-level debloat removes it. The lock-screen offer is kso and needs an Amazon account change. The display's `showWhenLocked` plus keep-screen-on is what keeps both out of sight; leaving any other app in front on a Fire brings them straight back.

In the code: android/app/src/main/AndroidManifest.xml declares the HOME intent filter; README "Amazon's apps and ads on a Fire" records the firmware behaviour. Verified on G0W0X8089434FB34, Fire OS 7.3.3.1 (PS7331/4463), API 28.
The same call shape works on ordinary Android, so the failure code alone does not tell you the device protects the package — check `pm disable-user` for the explicit `Cannot disable a protected package` message first.

In the code: android/app/src/main/java/com/plinth/display/HomeGuardService.java is the working mitigation. Verified on G0W0X8089434FB34, Fire OS 7.3.3.1 (PS7331/4463), API 28.
`enabled_accessibility_services` is a colon-separated list; replacing it silently turns off a user's other accessibility services. Read it, append, and set `accessibility_enabled=1` separately. Verify a reinstall end to end by clearing the setting first: a no-op install is easy to mistake for success.

In the code: mac/Sources/Plinth/ADB.swift `enableHomeGuard` and its call in `installApp`; scripts/build-agent-dashboard.sh APK build and `JAVA_HOME` selection; README "Amazon's apps and ads on a Fire". Verified on G0W0X8089434FB34 with `/api/action {"action":"install"}`: the list went from empty to HomeGuardService, `lastUpdateTime` advanced, and Home returned to the dashboard.
Dismissal only works on an unsecured tablet; with a PIN `requestDismissKeyguard` is refused and someone has to unlock it. Expect roughly 20 seconds after `sys.boot_completed` before the dashboard appears — polling immediately shows a white screen and looks like a failure.

In the code: android/app/src/main/java/com/plinth/display/MainActivity.java `onResume`; BootReceiver relaunches the activity after boot. Verified on G0W0X8089434FB34: reboot, ~47 s to boot, dashboard visible with no ad, Home still returned to the display.
