First Person Camera by Webbox - HellForge Release 1.0.347

INSTALL
Disable/remove previous camera and separate Dynamic Names Bridge entries.
Import this ZIP into HellForge and enable its single camera entry.
Keep Bingus Shared Loader enabled, then restart the game.
Existing settings and controls are retained. Never enable two camera versions.

RELEASE NOTES
- Interaction icons draw after the final first-person camera update.
- Immediate icon drawing avoids retained rectangle handles and GUI destruction
  during visibility changes and mission transitions.
- Faster confirmed FRV exit handoff and corrected mouse-input refresh for ADS.
- Same-owner first-person reactivation while driving at speed.
- On-foot autorange minimum of 5 metres for steadier close-range adjustment.
  The correction-angle limit remains; mech minimum is 20 metres.
- Includes the names bridge, dynamic gear hiding, registered mod weapon names,
  interaction markers, vehicle entry dots/key hints and common-sample labels.

COMPATIBILITY
For HellForge game build 25480438. Not for the live-game installation.
Bingus Shared Loader and other third-party dependencies are not bundled.
Modded names require usable HellForge metadata. Vehicle key hints indicate
nearby interaction points and do not check seat occupancy.

VALIDATION
The user confirmed correct icon alignment and a successful mission return
with icons enabled in 1.0.347, alongside the earlier FRV and autorange checks.
This release preserves every runtime file from the tested 1.0.347 package.
Offline regression checks passed; this is not a guarantee for every mod setup.

UNINSTALL
Disable/remove this entry and restart the game.
