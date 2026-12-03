LOCAL BF4 HUD / MDL3 dev.57 / F3 ADAPTATION
=========================================
Based on the supplied Helldiver POV 1.1.3. Local version: 1.1.3-bf4.1.
This is a local compatibility build, not an official upstream release.

For this setup use MDL3 dev.57; use Data Hub 0.6.6 for BF4 HUD 0.2.11.
Import this package to replace the original Helldiver POV, and replace BF4 HUD
with BF4-HoloHUD-0.2.11-dev57.zip. Enable one copy of each mod. No additional
Chef Shared Loader or Boot Mod Loader is needed on the native MDL route.

F3 toggles perspective. It uses a fresh binding ID (key_toggle_f3), so an old
saved F6 binding does not override it. Other keys/controller shortcuts and
camera settings retain the original behavior. Customize F3 through MDL's
provided Mod Bindings Menu if needed.

The native MDL context is distinguished from Chef's API. MDL on_update drives
the mod; a render callback is chained/restored with lifecycle cleanup. The
scalar HUD bridge reports actual first-person camera use, including blending.
In first person the companion HUD uses its existing aim offsets; in third
person it returns to the waist. No native offsets or DLL changes are added.

993 original/adapted POV mock assertions, 12 native MDL / real-source HUD
integration checks and 78 HUD tests passed. This is not an in-game test.
Original source and acknowledgments are retained below and in Source/.
No game deployment or live settings changes were performed by the build.

----- Original README (toggle-key references updated to F3) -----

Helldiver POV 1.1.3 - first person camera for Helldivers 2
======================================================

For the game since its 2026-10-20 update (Easy Anti-Cheat, plain Lua 5.1).
Pure Lua: no ffi, no memory reads or writes. It only uses the camera, unit and
GUI functions the game itself gives to Lua.

REQUIRES one of these loaders (not both: each replaces the game's boot script):
  * Chef Shared Loader 1.0.1 or newer - settings in its F9 menu
  * Boot Mod Loader 0.13.4 or newer   - settings in the in-game panel (F10)
                                         and in HD2 Mod Setting GUI

INSTALL
  1. Install the loader you use.
  2. Import this zip in your mod manager, enable it and deploy.
  3. Start the game. Try it in a private lobby first.

KEYS (change them in the loader's menu / the settings window)
  F3   first person on/off (until you close the game)
  F7   reset the camera (if it ever picks the wrong Helldiver)
  F8   Centre Reticle: mark / unmark the weapon in your hands
  F10  settings panel (Boot Mod Loader only; Chef uses F9)
  F11  mark what you look at: adds a marker kind, or makes a big structure an aim
       target (bug hole, tower...); press again to undo

CONTROLLER
  Settings > Controller Shortcut picks a button combo: hold the left trigger
  (LT / L2) and double-tap a D-pad direction (Down is the default; Up, Left or
  Right), or L3 + R3 together.
    (L3 + R3 = click both sticks in at the same time; one stick alone is the
    game's own button. The D-pad double tap only counts with LT held, so
    stratagem codes with a double tap in them never trigger it.)
    press        first person on/off (closes the panel when it is open)
    hold 1 s     settings panel (Boot Mod Loader; the D-pad moves in it like
                 the arrow keys) - on Chef Shared Loader: camera reset
    hold 2 s     camera reset (Boot Mod Loader)
  For a double tap, "hold" means holding LT and the second tap.
  The D-pad moves in the panel. The game still sees it too (a mod cannot hold
  input back): the D-pad can use stims or grenades in a mission.
  The left trigger counts as aiming (aim offsets, aim zoom).

FEATURES
  Camera     forward/up/side offsets, near clipping, body clearance when you look
             down, head smoothing, blend time between first person and the game
             camera, backward-movement shift.
  FOV        add to the game's FOV, or a fixed FOV; the game's own aim zoom is kept;
             extra aim zoom; wider while you sprint.
  Aiming     separate aim offsets; aim alignment (off / fixed distance / smart).
  Enemy      Enemy Distance: when the game aims at an enemy or a target (fabricators,
  Distance   bug holes, nests, towers...), the centre of the screen lines up at its
             exact distance. Works with Fixed distance and Smart, on foot, in mechs,
             on emplacements and on the FRV gun.
  Vehicles   own settings group ("Helldiver POV - Vehicles" in the settings window):
             mech, FRV, tank (driver, gunner, passenger) and emplacement
             settings, each block starting with its camera setting.
  Situations the game camera at terminals and the map, on emplacements, in mechs,
             in the FRV (passengers can keep first person), in tanks; vehicle
             offsets when you keep first person in one. Scopes, hellpods and death
             always use the game camera.
  Hiding     your head and helmet, neck and undergarment; gear (backpack, stowed
             support weapon; guard dogs are left alone); your cape and its
             shadow (first and third person); your chest and shoulder armour
             in first person (Hide Torso Armour - learned from the game's own
             scope view: aim down a scope once with each armour).
  Shield     with the ballistic shield in hand the view moves to its window;
             aiming zooms in; your shoulder close to the view is not drawn.
  Icons      Precise Interaction Icons (Extras): the game draws its pickup icons
             from its third-person camera, so in first person they sit beside
             the item, and no mod can hide or move them. This draws an extra
             marker exactly over each pickup, with the game's own icon
             pictures (recreated as small markers with Claude): samples,
             supply boxes, medals, credits, slips, support weapons, backpacks,
             mines, mission items, each group with its own switch. F11 marks
             anything else you look at. Range: about 8 m, 25 m or 50 m.
  Reticle    Centre Reticle (Extras): a small reticle in the middle of the
             screen, where the game aims (with Aim Alignment Smart). Hold a
             weapon without one (snipers) and press F8 to mark it; F8 again
             unmarks it. Or set it to Always. Also in FRV and tank passenger
             seats. Not shown on your ship, in a scope, while the stratagem
             button is held (Ctrl / LB; after a code, until the ball is thrown
             or 5 s pass), or from taking out a grenade until it is thrown
             (G / D-pad right, then fire). Reticle In Third Person shows it
             with first person off too. Reticle Style (the game's look, or one
             of 12 shapes that follow the gun), Colour, Size and Thickness.
  Learned    What the mod learns (F11 marks, marked weapons, guard dog
             backpacks) is kept in helldiver_pov_learned.txt next to the
             settings file, each line with the time it was learned (and its
             name when known). Delete a line to forget it.
  Destroyer  first person on your Super Destroyer too.

AFTER A GAME UPDATE
  Nothing here depends on the game's memory layout, so an update does not break the
  mod by itself. What can change: the numbers the game uses for what you are doing
  (in a vehicle, at a terminal...). A number the mod does not know gives the game
  camera for that moment, never a crash. If something new feels wrong after an
  update, turn on Diagnostic Log and send helldiver_pov.log: it names the unknown
  numbers and the game build. Your loader may also need its own update.

ABOUT ITEM AND PICKUP MARKERS
  The game places its markers (pickups, pings, the floating crosshair) from its own
  third-person camera, which no Lua mod can move. So first-person mods show them
  drifting, worst for things close to you. "Aim Alignment: Smart" turns the view so
  the spot the game is aiming at, including the ground at your feet, sits where its
  markers do: a pile of dropped gear you look at lines up much better. It is not a
  complete fix, and nothing short of moving the game's own camera can be.

CHANGES
  1.1.3  Hide Cape: with some armours (IE-57 Hell-Bent, for one) an arm piece
         could be hidden instead of the cape, because it sits further behind
         you than the cape. Only the game's actual cape pieces are hidden now.
         Fixed errors when first person was switched on in the Pelican seat
         view after it had been off for the mission.
         One more unwanted marker removed.
         New setting Hide Torso Armour (off by default): in first person your
         chest and shoulder armour (and their shadow) are hidden so they can't
         block the view, instead of raising Near Clipping, which also cuts
         into weapons. It learns which pieces to hide from the game itself:
         aim down a scope in first person once with each armour, and the
         pieces the game hides there are hidden from then on. Works with
         modded armour.
         New setting First Person on Foot (on by default): switch it off to
         keep the game camera on foot and use first person only in mechs,
         vehicles and emplacements, each following its own setting.
         The settings panel, SIGNAL LOST and the pickup labels now use the
         game's own font (the old pixel font is used if it isn't loaded).
  1.1.2  Hide Neck: the neck, collar and undergarment could show again after
         aiming down sights (the game switches them back on itself). They are
         now hidden again as soon as you leave the scope, and checked a few
         times a second in case the game shows them again.
  1.1.1  Centre Reticle can now be used in third person (new setting Reticle
         In Third Person, off by default). New settings to change its look:
         Reticle Style (the game style, with or without bars, or one of 12
         shapes: dot, circles, arc, crosses, diamond, square, chevron), Reticle
         Colour, Reticle Size and Reticle Thickness. Centre Reticle has a new
         choice, Always, also with stratagems and grenades (never hidden).
         New setting Smart: Ignore Recoil Jumps (on): while firing and for 1 s
         after a shot, readings further out than when the shooting started
         are ignored, so recoil no longer throws the aim out to 100 m.
         Centre Reticle sits where the game sends the shot (the gun line where
         it meets the game camera's aim), not at the alignment distance.
         On Death has a new choice, Helmet cam (experimental): the view stays
         in your dead Helldiver's head; SIGNAL LOST if the head is blown off.
         New setting Ragdoll Head View (experimental, off): knocked over, the
         view turns with your head until you get up.
         Enemy Distance: Near Walls First now counts walls up to 25 m away
         (was 12 m).
         Fixed: the Pelican's seat view at extraction (the cut to the outside
         shot dropped your Helldiver since 1.0.5); icons losing their colour
         with a big Centre Reticle. Nothing can be marked on the Super
         Destroyer any more (unmarking still works).
         Helmet cam: the view sits just in front of the visor; a head blown off
         is followed for 3 s before SIGNAL LOST. Mech Aim: Moving Reticle
         uses your Reticle Style, Colour, Size and Thickness, moves faster
         and finds enemies further from the centre of the screen (8 degrees,
         was 3). An explosion that destroys your head: the helmet cam rides
         your neck for 3 s instead of cutting straight to SIGNAL LOST. It
         also takes over at once (a fall death showed the game camera for a
         second). Reticle Thickness now changes the game style (ring, dot
         and bars) and the Dot properly too.
         New setting Sprint FOV Change (5 degrees; 0 = off): the view widens
         while you sprint and eases back as soon as you slow down (told from
         a jog by speed: your jog's speed is learned the first time you jog).
         Fixed: heads floating where you died in first person; icons losing
         their colour (in and out of mechs and on foot): fewer colours made a
         frame, every marker is drawn on whole pixels (labels and pictures
         went grey or white, worse further away), and every marker is sent
         again every few seconds, so a spoiled colour does not stick. A
         label's dark plate is drawn under its letters (labels went grey
         further away).
         The game-start walk-in on your Super Destroyer goes to first person
         sooner (the slower wait is kept after the war table and when joining).
         Two more things that are not pickups are no longer marked.
  1.1.0  New setting On Death: Signal lost turns your view into a helmet
         cam - when you die the screen goes black with SIGNAL LOST until
         your reinforcement drops in. Game camera (the default) is as before.
  1.0.9  The specimen case (mission objective) is named, with the specimen
         picture (it showed as 900). First person in the Gator (mission vehicle):
         driver and gunner seats, a Gator Camera setting (which seats get the
         game camera, like FRV Camera) and each seat's own Down / Up, Back /
         Forward and Left / Right sliders. No aim alignment in the Gator.
         Terminal FOV Change moved right under Game Camera at Terminals.
         Fixed: with some guns the mod kept switching between the gun and
         its own parts as "the weapon in your hands", so Aim Alignment Smart
         stopped measuring what you pointed at.
         Boot Mod Loader 0.13.4 or newer is needed now (older versions show
         at most 32 settings a section).
  1.0.8  Safer on the ship: a camera showing a menu or the walk-in to a mission
         is no longer touched (crashes at the war table as a mission started).
         New Extras setting: Terminal FOV Change, a field of view just for
         terminals in first person.
  1.0.7  The log notes the first time each kind of request is refused
         because the game had already removed what it was about (for crash
         reports). One more thing that is not a pickup is no longer marked.
         The SSSD drive (mission objective) and the steriliser are named.
         The mech health probe (Diagnostic Log, in a mech) has moved to the
         Mech HUD.
  1.0.6  Safer around things being destroyed: the mod no longer asks
         anything of a unit (or of a camera on it) once the game has removed
         it - a player's game crashed when an FRV blew up and when a hellpod
         landed. Fixed a crash when picking up the break-action shotgun with
         Diagnostic Log or Testing: Shotgun Detail Lock on (that test setting
         is removed). One more thing that is not a pickup is no longer
         marked.
  1.0.5  Safer when joining another player's game: when the game starts
         tearing worlds down, the mod lets go of everything it holds before
         touching anything (players reported crashes now and then when
         joining).
         Enemy Distance: anything learned as an aim target with F11 that
         turns up all over a map (more than 60 of it) is taken for scenery
         and no longer lined up on - an accidental F11 on a rock no longer
         pulls the view onto every rock in sight. Two such kinds the tester
         had picked up by accident (a rock and a piece of ground) are never
         aim targets. Another part of the illegal broadcast is an aim
         target for everyone. The C4 pack has the C4 picture, and its remote
         the C4 brick and spark from it (labels C4 and C4R). One more thing
         that is not a pickup is no longer marked.
         Testing: with Diagnostic Log on, in a mech, the log records what the
         game shares about the mech's health (what the new Mech HUD optional
         file is built on), and with the break-action shotgun in your hands,
         how close the cameras are to it (for its flicker). Testing: Shotgun
         Detail Lock (Extras, off by default) is a test for that flicker.
  1.0.4  Performance: Precise Interaction Icons are much lighter with many
         items in range. Minefields at Up to 100 m took 2-7 ms a frame to
         find; now under 1 ms. Items far away are checked a few times a
         second instead of every frame, markers that have not moved are not
         redrawn, and enemies and armour pieces no longer count as someone
         carrying an item (that also hid items lying next to an enemy).
         The 40 markers are the 40 nearest on screen; things behind you no
         longer use them up. The gold diamonds are smaller, for less clutter
         in minefields. One True Flag is marked with the support weapons; a
         few more things that are not pickups are no longer marked.
         Prone after diving backwards, the view no longer slides past your
         head (only your legs showed).
         Head Smoothing: 0 is off now (20 is the default, below 0 a bigger
         bob, -20 twice the real one); your setting carries over.
         With Performance Readout and Diagnostic Log on, a second line every
         5 s shows where the mod's time goes. The log holds twice as many
         lines, and the chattiest lines are written less often.
  1.0.3  The sample container is no longer marked on players standing still.
         CC1 (a crate) is never marked. With Diagnostic Log on, a marker near
         someone standing is logged with where it sits against them. Chef
         Shared Loader 1.5.1 or newer: the settings have Main, Vehicles and
         Extras headings that fold open and closed.
         Ballistic shield in hand: Aim Alignment no longer reads the gun (held
         one-handed beside the shield, it read 10 m whatever was in front); the
         view lines up at the Fixed distance, and Enemy Distance still wins.
  1.0.2  Toggle aim works with Extra Aim Zoom and the Aim offsets: the mod now
         also reads the game's own aiming (standing, crouched and prone), not
         only a held right mouse button / left trigger. Head Smoothing goes down
         to -40: below -20 the head bob is made bigger (-40 is twice the real
         bob).
  1.0.1  Chef Shared Loader: first person on the Super Destroyer again (the
         camera was wrongly set aside on the loading screen and Chef keeps the
         same world into the ship). With Diagnostic Log on, a sudden one-frame
         jump of the camera is written to the log. Tank seat cameras reach
         further: Back / Forward -5 to 5 m, Down / Up -1 to 5 m, Left / Right
         -3 to 3 m. Tank driver and passenger offsets now stay fixed to the
         tank (they follow the way your seated Helldiver faces), so turning the
         view no longer swings the camera round your head. The gunner's still
         follow the view, as the turret does.
  1.0.0  First public release. Defaults are the tested settings: first person in
         mechs (Mech Alignment 50 m, Mech Aim: Glide 5 s), icons for samples,
         currency, support weapons and backpacks. The maxigun (MXG) and its
         backpack (MXB) have their pictures. (0.5.x below were test builds.)
  0.5.60 Precise Interaction Icons: new range Up to 100 m.
  0.5.59 The weapon in your hands stays the weapon in your hands: a marked gun on
         your back no longer takes over for a frame at a time (the shotgun
         flicker).
  0.5.58 Hide Gear never hides the weapon in your hands (the break-action
         shotgun still vanished for moments while running).
  0.5.57 Icons: the lure mine is marked (LUR, Icons: Mines, the anti-personnel
         mine picture); caltrops have their own picture (the mine with a
         lightning bolt). F11 never marks your own gear or the weapon in your
         hands, marks a small thing near the centre before anything else, and
         only takes aim targets 15 m or more away.
  0.5.56 Mech Aim: Moving Reticle - the gold X is smaller.
  0.5.55 The break-action shotgun no longer flickers or hides in your hands
         (it took turns with a marked weapon on your back as "the weapon in
         your hands", and a short gun could be taken for a backpack). Markers
         gone: 0EC (the shotgun's shells), 1F (on the tank), 269.
  0.5.54 F11 never marks flat planes (544 in a mech, 7BA) and only takes aim
         targets 5 m or more away (a second F11 in a mech took a part next to
         the camera). The Epoch and the hover pack are never taken for guard
         dog backpacks (they stayed on show on your back).
  0.5.53 Mechs: new Mech Aim: Nearest (25 m, down to 0 = as on foot) - an enemy
         nearer than this is lined up at this distance. The Moving Reticle is a
         small gold X. F11 in a mech no longer takes your own mech as an aim
         target (and one taken already is ignored). The G-72 Entrenchment Tool
         is marked (ENT, Icons: Support Weapons).
  0.5.52 Sliders read Down / Up and Back / Forward (like Left / Right: the
         second word is the positive side), tank seats included. Icons: Learn
         On Pickup removed (markers come from the game data and F11). Sample
         containers are in Icons: Samples; the Cremator backpack has its
         picture. Game Camera at Terminals (was "and Map": the war table always
         uses the game camera). Clearer descriptions for F3, Precise
         Interaction Icons, Samples, Mines (melta mine) and Enemy Distance.
  0.5.51 Aim Alignment: Barrel removed (Off / Fixed distance / Smart). Mechs: the
         Moving Reticle is off by default; instead the view glides to an enemy or
         structure over Mech Aim: Glide (2 s). The illegal broadcast tower's head
         is an aim target. F11 on a big thing far away (bug hole, tower...) makes
         it an aim target, F11 again removes it. Pictures: ammo (the HUD's three
         rounds), stims (a syringe like the HUD's), supply pack, ballistic shield,
         belt-fed GL backpack, melta mine (MEL), defoliation tool (DEF, now
         marked). A pistol magazine (4FF) is no longer marked.
  0.5.50 Aim Alignment is now Off / Fixed distance / Smart / Barrel: Smart is the
         old Weapon only (the old Smart and Weapon distance are gone - an old
         settings file moves to Smart). Hide Neck renamed. Icon pictures for the
         ammo box (the game's three rounds), stims (a syringe), the break-action
         shotgun (drawn), Dog Breath (DB) and the Apex, Spear, W.A.S.P.,
         recoilless, airburst and autocannon backpacks. The cardboard box (8F) and
         a marker on chargers (D69) are gone.
  0.5.49 Icon pictures corrected and added from the tester's list: MG / HMG swapped,
         grenade launcher, autocannon, belt-fed GL, W.A.S.P., Spear, airburst, EAT,
         laser cannon, quasar, Solo Silo remote, Breaching Hammer, portable hellbomb,
         jump and warp packs; new: Apex, Epoch, Leveller, Las Nova, Meltagun,
         De-Escalator, spear gun, all five mines, specimen container, camera,
         resupply box.
  0.5.48 The right game icons for common / rare / super samples, medals, super
         credits and requisition slips (picked by the tester). The resupply box's
         label is RSP now (RS is the rare sample).
  0.5.47 Icons: Game Pictures (Extras, on): markers show the game's own icons -
         common / rare / super samples, medals, super credits, the egg, grenade
         boxes, and the stratagem icons of the support weapons and backpacks
         (the nearest 20 markers; the rest and unknown items keep the diamond).
  0.5.46 Mech Aim: Moving Reticle follows an enemy quickly (as on foot) and picks up
         small targets near the aim line (the illegal broadcast's speakers). In a
         vehicle nothing within 2 m of the view is marked (a marker on the mech's
         joystick).
  0.5.45 Default settings are now the tested ones (Aim Alignment Weapon only, Slow
         Glide 5 s, Mech Alignment 25 m, icons for samples and currency only...);
         Performance Readout and Diagnostic Log off. Your own settings file is kept.
  0.5.44 Mech Aim: Moving Reticle (Vehicles, on): in a mech the view no longer turns
         for enemies; a reticle moves to where the shots land on the enemy in your
         sights. Dead enemies are no longer lined up on. Bug holes and the illegal
         broadcast's speakers count for Enemy Distance. Icons: Learn On Pickup (off
         by default): markers come from the game data and F11 marks only.
  0.5.43 Reinforcements: the game camera while your pod falls from orbit, first
         person once it lands (no more flicking). Apex (and other long guns) found
         in your hands - F8 works - and hidden on your back without turning round.
         In mechs and other seats the enemy distance only counts an enemy the aim
         line really passes through and eases more slowly (steadier far shots);
         the on-screen distance in seats is the seat's. Labels CAM (tactical video
         camera), HB (portable hellbomb), DES (De-Escalator).
  0.5.42 Enemy Distance also lines up on destructible objectives (fabricators,
         bunkers, jammers, spore spewers, nests, eggs, emplacements...), on foot
         and in mechs. Grenadier Battlement: its launcher is no longer marked GL.
         Label AMN (SEAF artillery: mini nuke). F8 finds a long gun held low and
         across (Apex at the hip, crouched). A support weapon stowed on your back
         (Apex) stays hidden crouching and spinning. Faster: the mod's scans of
         the world's units are spread out more and remember what they found;
         Performance Readout now also logs where the mod's time goes.
  0.5.41 Enemy Distance: never nearer than Weapon Only: Nearest (10 m); when the
         enemy is lost, Weapon only / Barrel go on from the nearest of 10/25/50/100 m
         (Fixed eases back); works in mechs, on emplacements and the FRV gun too;
         ~40 more enemy kinds (variants, turrets, cannons, Factory Strider,
         Gunship...); new Enemy Distance: Near Walls First (a near wall or rock the
         gun measures beats an enemy behind it). New Running Distance (25 m while
         running or sprinting, Weapon modes). New Performance Readout (Extras).
         Markers: gear and sample containers on other players hidden reliably; a
         picked-up keycard / coordinates no longer stays marked; F11 finds big
         things through their box (up to 30 m). Labels: WRP, CRM, CRB, FUS, CRG, PLT,
         SPC, OBJ, EGG and the SEAF artillery shells (ANP, AEX, AHY, AST, ASM).
         A weapon in front of you (speargun reloading) is never hidden. Solo
         (Commando) reinforcements are picked up without the 45 s wait.
  0.5.40 Enemy Distance (experimental, default on): when the game aims at an enemy, the
         screen centre lines up at its exact distance (any range), on top of any Aim
         Alignment except Off; idea from Aim Fix for First Person Mods (own code).
  0.5.39 Settings menu reorganised (the same order in every menu): alignment
         settings right after Aim Alignment; FRV, tank and emplacement settings
         after their camera setting; shields, icons, Centre Reticle, Controller
         Shortcut and Diagnostic Log in Extras. Side sliders read Left / Right.
         Emplacement / FRV Gunner Alignment split into FRV Gunner Alignment
         and Emplacement Alignment (both start at your old value). Removed:
         Panel Navigation (always the D-pad), Forget Learned Icons, Icons:
         Primaries and Sidearms (primaries and sidearms are never marked),
         Weapon Only: Steps, Reticle Look (always the game style) and Reticle
         Ring Follows Gun (the ring always follows). Australian spelling.
  0.5.38 Weapon aim keeps lining up while hovering with the hover pack (jumps and
         the jump pack still hold). Aiming down sights ends the Reload Hold.
         Hold While Turning removed (always on).
  0.5.37 Weapon aim: with the ballistic shield, the distance holds at the hip and
         is measured while aiming through the window. New Extras options:
         Slow Glide Consistent Speed (off = the earlier quicker glide), Hold
         While Turning (off = keeps measuring while you turn), Reload Hold (s)
         (the distance holds after a reload until you fire or this many
         seconds; default 6). Nothing is learned when a mission unloads right
         after an interact press (two false icons removed).
  0.5.36 Weapon aim: the distance holds while firing any pistol or SMG (any gear,
         one or two hands) and while reloading (R / X, then 3 s). Slow Glide
         moves the same number of metres every second at every setting (it
         used to drop fast and crawl at the end). Leaving a mission early: the
         ship is recognised again, so its hellpod keeps the game camera.
  0.5.35 Weapon aim: the distance also holds while firing with the ballistic shield in
         hand (aiming through its window) and with the directional shield worn
         (pistols, SMGs) - the mod saw two hands on the gun there.
  0.5.34 Weapon aim: firing a gun held in one hand (with the ballistic or directional
         shield) no longer pulls the distance in to 10 m - it holds while you fire.
         The Sai is labelled SAI.
  0.5.33 Mines labelled: APM anti-personnel, INC incendiary, GAS gas, ATM
         anti-tank (Icons: Mines). Unmarking with F11 removes the markers at
         once. Up to 80 markers (was 40), labels on the nearest 40. Going
         down and then leaving the mission no longer waits for a
         reinforcement.
  0.5.32 Mark What You Look At (F11, keyboard): learns whatever lies nearest
         the centre of your view (within 15 m) as a marked kind - for mines
         and anything else never picked up; press again to forget it. Icons:
         Mines (caltrops CAL). The Scythe (SCY) is with the primaries.
  0.5.31 Back on the ship after a mission: the camera is picked up about a
         second sooner (it can sit to either side of you). Mech Part Test
         removed (none of the parts was the shoulder box).
  0.5.30 Hellpods on the Super Destroyer keep the game camera (first person
         only once a pod has landed in a mission). Setting renamed:
         Emplacement / FRV Gunner Alignment.
  0.5.29 Hellpods: on the ship first person only while getting in and while
         the pod moves down the tube (not over the drop zone screen); you
         look where your Helldiver faces; a mission landing picks up 0.5 s
         sooner. Emplacement Alignment Distance (Vehicles, 25 m) for
         emplacements and the FRV's gun. Tank passenger seats keep your
         weapon (reticle and aim readings). Jump pack label JMP; the crate is
         gone; kinds learned in game follow Icons: Miscellaneous.
  0.5.28 Leaving a mission early no longer waits for a reinforcement (your
         Helldiver vanishing is not going down). First Person in Hellpods
         (Extras, on): getting in, the slide, climbing out; the drop from orbit
         keeps the game camera. Aim: a change of distance under way finishes
         in scope view; a pistol held in one hand (carrying something) gives
         readings. Breaching Hammer marked (BH, support weapons). "Other
         Carryables" is now "Miscellaneous" (hellpods). Mech Part Test
         (Vehicles, experimental): shrinks one named part of your mech.
  0.5.27 Icon labels for the tester's support weapons and backpacks (RG, AMR,
         QC, SPR, WSP, AC, RR, SUP, HOV, SHG, ...); sample container SMP;
         hellpods marked (POD), the hellpod slide and explosive fuel barrels
         not. Reticle: the bars stay in the centre with the dot, only the ring
         follows the gun; moving spreads the bars 1.8x (measured in clips).
         Weapon Only: Ranges 10/25/50/100 (50 added). Slow Glide moves at one
         even pace. Mech Alignment Distance (Vehicles, 50 m). Getting into a
         hellpod no longer counts as going down (no 45 s reinforcement wait);
         the war table always gets the game camera.
  0.5.26 Icons: every pickup and carryable of the game is known from its data
         file (generated_entities.dl_bin), in groups with their own switch
         (Extras): Samples (CS / RS / SS by rarity), Supply Boxes, Medals,
         Credits, Slips, Support Weapons, Backpacks, Mission Items, Other
         Carryables (all on) and Primaries and Sidearms (off). Unnamed kinds
         show the start of their id. The heavy machine gun itself is now
         marked (HMG; "B7" was its magazine). The black box is back.
         Settings panel: holding up / down keeps scrolling.
         Reticle Look: Game style (new, default) - the game's dot, ring and
         bars; the bars spread standing, close in crouched and prone, widen
         moving. Reticle Ring Follows Gun (on): the ring sits where the gun
         points and lags a little; the dot stays in the centre.
         Weapon Aim: Slow Glide (s) (Extras, 0 = off): a new distance is
         followed at once but slowly.
  0.5.25 Weapon only / Barrel: Weapon Only: Three Ranges (Extras, on) - just
         three distances: near (10 m) up to about 15 m, where the distance
         can really be measured; 25 m beyond that; 100 m only when the gun
         line is clearly parallel. Overrides Steps.
  0.5.24 Aim Alignment: new choice Barrel (experimental) - the old 0.2.4-0.2.6
         Weapon idea brought back: the view looks where your gun barrel points
         (its line averaged over 0.8 s), out to the Weapon only distance. Only
         on foot with both hands on the gun, not while turning fast,
         reloading or using stratagems, and only while the barrel is within
         about 10 degrees of the game's aim; otherwise it is Weapon only. It
         fades in and out. Uses the Weapon Only options too.
  0.5.23 Aim Alignment Weapon only: scales up past 20 m again - when the gun
         and camera lines are nearly parallel, the gun's direction averaged
         over a moment (the idle sway cancels out) gives the distance, up to
         100 m. Steps: 10, 20 ... 100 m, never under 10 m (Weapon Only:
         Nearest, now 10 by default), and it changes step only when a reading
         is 7 m or more from the current one (10 to 20 at 17 m, back to 10 at
         13 m). Changing the alignment settings starts afresh (it could stick
         at 10 or 20 after switching).
  0.5.22 Aim Alignment Weapon only (tester's suggestions): no fallback at all
         (it never goes out to 100 m when the lines look parallel; it keeps
         the last distance it read); never nearer than Weapon Only: Nearest
         (Extras, 8 m); Weapon Only: Steps (Extras, on): snaps to 10, 20, 30,
         40 or 50 m and moves on only once a reading is well into the next
         step. Weapon distance is unchanged.
  0.5.21 Icon Labels: the samples taken from the hashlist that were not seen
         in game yet show the start of their id (2 characters, 3 when another
         known item starts the same, e.g. B4D next to the stims box's B4), so
         they can be told apart and named. Same for any unnamed learned item.
  0.5.20 Weapon distance: no more drops to the fixed distance while you stand
         still - when the distance cannot be read (gun at rest, put away),
         the last one is kept, as Weapon only does; the Alignment Distance is
         now only what "far away" means. Both Weapon modes glide to a new
         distance a little quicker.
  0.5.19 Icons: every sample kind found in the community hashlist
         (github.com/HW12Dev/Helldivers2-Hashlist) is marked from the start:
         SS for super samples, SMP for samples whose rarity is not confirmed
         yet. No change to the aim.
  0.5.18 Weapon only / Weapon distance: a change in the distance is only
         followed when the view would show it (more than about 0.4
         degrees): no more micro adjustments at 15-30 m after looking at a
         wall. Diagnostic Log: the time and the alignment distance are shown
         at the bottom of the screen, so a screen recording can be matched
         to the log without noting times.
  0.5.17 Weapon only / Weapon distance: no more swinging between about 15 m
         and 100 m at mid range (the gun and camera lines meet at a shallow
         angle there; a moment just under the old 2.5 degree limit read as
         100 m, the next as 15 m): between 1.5 and 2.5 degrees nothing moves
         now. Icons: the Rover's backpack is marked (RV), like the other dogs.
  0.5.16 Weapon only / Weapon distance: back to the 0.5.12 way of reading
         the distance (0.5.13-0.5.15 made the magnetism worse, running
         downhill most of all), with two additions that only ever hold the
         view still: no new reading while you turn the view fast, and a gun
         line that misses the camera line is ignored instead of read as far
         away. Icons: "SMP" was not the sample container (it floated in front
         of your face) - gone; HMG labelled (it had been taken for a guard dog
         backpack); the black box is no longer marked (mission items are left
         out). Mech Near Clipping removed (it changed nothing in game).
  0.5.15 Weapon only / Weapon distance: no more jumps out to 100 m while
         firing at a close wall (a recoil kick that points the gun's line
         away from the camera's is no reading at all, not "far"); stray far
         readings are not averaged in; walking with the gun carried low no
         longer pulls the distance in (only the ground is followed, a
         "wall" is held). Mech: Mech Near Clipping (35 cm, Vehicles): the
         mech's own shoulder plates next to the view are cut away; the aim
         is unchanged. Icons: the sample container (SMP) is marked where it
         lies, not on anyone's hip; STM stims, STW the Stalwart; a shelf,
         the Stalwart's magazine and plates of your own body are no longer
         marked (nothing under your feet); something carried is only taken
         as carried by someone standing; things lying still are never taken
         for moving. Diagnostic Log: what the ship's camera search measures.
  0.5.14 Rare samples are labelled RS (like resupply boxes), not RA.
  0.5.13 Weapon distance / Weapon only alignment: the spot you aim at is kept
         on the ground or a wall while you turn or walk (the gun's animation
         lags the view when turning: circling over the ground pulled the view
         about); a big change (a new wall) is followed in about half a second,
         small ones (idle sway, recoil) are averaged out; gun lines that miss
         the camera line no longer count as "far". Centre Reticle: stays with
         one hand on the gun (running, switching to it while running); a
         grenade held and let go brings it back within a second. Icons:
         nothing carried by anyone (SEAF soldiers' weapons), nothing moving;
         sample containers dropped where you fell; labels CS, RS (rare
         sample), SS (super sample), SG (spear gun); guard dogs themselves, a
         shovel, your grenade and a few parts no longer marked. A jump pack is
         never taken for a guard dog backpack. Mech Gun line view 7 cm higher
         (it clipped the right shoulder uphill); Mech Forward moves along the
         aim line. Your ship: the camera is found standing still too.
         Diagnostic Log: 50000 lines.
  0.5.12 Centre Reticle: stays on when you look down while walking (it went
         until you looked up again); the stratagem button hides it only while
         held - after a code it stays hidden until the ball is thrown or 5 s
         pass, and opening and closing the menu without a code brings it back
         at once. Icons: something lying right under you (a sample container
         you crouch on) is learned when you pick it up; the machine gun's
         magazine is no longer marked. Weapon distance / Weapon only and
         the reticle: pistols (shorter than 20 cm) can now be found in your
         hands.
  0.5.11 Icon labels from testing: MDL medals, MG machine gun, EAT expendable
         anti-tank, GD guard dog backpack, HD hot dog backpack, BB black box.
         Salute pods are no longer marked; another small part of your own
         gear is never learned. The guard dog's backpack is never hidden.
  0.5.10 Weapon distance alignment: firing at a close wall lines up again
         (0.5.9 ignored the gun while it recoiled); the idle sway is still
         ignored. New Aim Alignment choice Weapon only (experimental): no
         fixed distance at all. Icon labels from testing: RS resupply box,
         CS common samples (three kinds), JP jump pack, H hellpod slide; the
         sniper's part is no longer marked. The Diagnostic Log now runs for
         about 3-4 hours (20000 lines; 50000 from 0.5.13) before it stops.
  0.5.9  Weapon distance alignment: no more sideways swing while standing
         still (the idle sway made far targets read as 15-30 m: a reading
         now needs a clear angle and has to hold for 0.6 s); pistols use it
         too. Icons: the pickups confirmed in testing are marked from the
         start for everyone (ammo, grenades, stims, supply and resupply boxes,
         medals, super credits, requisition slips, common samples, sample
         containers, salute pods); Icon Labels shows two letters over each
         marker (or the first two characters of an unknown one's id).
  0.5.8  Weapon distance alignment: no more pull while reloading, on the
         stratagem button or with the idle sway (the gun only counts when it
         is steady and truly crosses the camera line; small changes are
         ignored; it holds through reloads and freezes during stratagems).
         Icons: never things that move along with you (parts that appear when
         climbing), never the stratagem ball; a sample container you drop
         and pick up again is learned.
  0.5.7  Aim Alignment: new Weapon distance (experimental). How far away your
         shot lands is worked out from where your rifle and the game camera
         point (they cross at the spot the game aims at), so close walls and
         dunes line up; pistols and an empty hand use the fixed distance.
         Learned file: names for the items matched from the tester's notes.
  0.5.6  Centre Reticle: the gun in your hands is the one with both hands on
         it (no more reticle with the pistol out looking up, or lost spinning);
         firing no longer flickers it off. Icons: picked up from further away,
         and from right under you (lying on a sample container); drawn in
         vehicle seats too; the learned file says when each was learned and
         names the known ones; the pop-up names them when known.
  0.5.5  Centre Reticle: hidden from taking out a grenade (one press of G or
         D-pad right) until it is thrown. Includes 0.5.4.
  0.5.4  Settings panel: no longer stuck on screen after a loading screen (it
         closes when the world changes). Icons: learned even though the game
         takes the item the moment you press (ammo boxes were missed); a thing
         kicked away is not learned (hellpod lids); Forget Learned Icons.
         Centre Reticle: finds the sniper again (measured at the gun's middle)
         and keeps it through fast turns. Diagnostic Log: more aim-probe data.
  0.5.3  Centre Reticle: not for a weapon on your back when you look up, lie
         prone or dive; stays on while the marked weapon is in your hands
         (running, sprinting); hidden while a stratagem ball or a grenade is
         in your hand; works in passenger seats. Icons: A counts as interact;
         the log says what changed after each press. Shield Near Clipping 32 cm
         by default. Diagnostic Log: an aim probe (does the game keep an aim
         point the mod could use?).
  0.5.2  Centre Reticle: only for the weapon actually in your hands (pointing
         where you aim; it showed with the pistol), gone in the scope view, on
         your ship, during stratagems and grenade throws. Icons: learning also
         works through the pickup animation and never takes your own gear;
         the log says what was near when you pressed interact. Shield Near
         Clipping is off by default (0) and goes up to 45.
  0.5.1  Precise Interaction Icons and Centre Reticle (new Extras group, F8).
         Guard dogs: their backpacks are known by kind (the Hot Dog's and the
         Rover's from the start, others once seen), so a dog is never shrunk
         on its first flight. Shield Near Clipping goes up to 60 cm.
  0.5.0  Multiplayer: while you are down the game camera follows a teammate,
         and he could be taken for you; now nothing is picked until your
         Hellpod comes down (or 45 s pass, for a "down" that was not one).
         Ship: the camera is found within seconds when you run off without
         turning (it took 15 s). Shield Near Clipping (15 cm): your left
         shoulder no longer pokes into the view with the shield in hand.
  0.4.9  Hide Gear never hides the ballistic shield (on your back it is
         mostly out of view): switching it off and on again in 0.4.8 could
         show a second shield inside it, in your hand and on the ground.
  0.4.8  Hide Gear: the ballistic shield on your back is switched off instead
         of shrunk (the game crashed firing the tank cannon with it shrunk).
         Things sitting at your feet are never looked at as gear (seen seated
         in a mech or tank and crouched with the shield). Every line in the
         log starts with the time of day.
  0.4.7  In a vehicle seat (mech, FRV, tank, emplacement) the mod no longer
         looks at the units around you at all (the game crashed seconds into a
         mech while the mod was measuring the mech's parts). New defaults:
         Shield Forward / Back 0 cm, Shield Aim Zoom 35 %.
  0.4.6  Defaults copied from the tester's settings file (controller shortcut:
         hold LT + double-tap Down).
  0.4.5  Shield Aim Zoom (25 %): aiming with the ballistic shield in hand zooms
         in, so its window is bigger. Defaults are the tested settings: Hide
         Gear Both, shield 6 cm down, 8 cm left, 5 cm forward, controller
         shortcut hold LT + double-tap Down.
  0.4.4  Ballistic shield: recognised by what it is (it was missed, and a flat
         part of your armour was taken for it); never hidden while in your hand.
  0.4.3  Hide Cape: fixed a crash after changing capes at the armoury; a new cape
         is found and hidden by itself.
  0.4.2  Hide Cape: the armour piece hanging behind you is switched off (the
         name guesses found nothing). Shield: wider detection, and the log names
         what is at your hands.
  0.4.1  Hide Cape also works in third person (F3 off, vehicles, terminals).
  0.4.0  Hide Cape (and its shadow), experimental. Ballistic shield: with it in
         your hand the view moves to its window (Shield sliders). Hide Gear: the
         airburst backpack no longer shows while you hold its launcher (parts of
         a hidden weapon were taken for a guard dog).
  0.3.9  Hide Gear: the airburst backpack hides again (its rockets were taken for
         a guard dog); a dog flying off a hidden backpack makes it a dock at
         once. Aiming down while aiming: left/right lines up too, so shots land
         on the reticle. Pelican alone: the view starts where you were looking
         and turns to your seat (no flash out the back). Ship: leaving the war
         table gives first person back without moving.
  0.3.8  Guard dogs: a dog docked on a hidden backpack is noticed (it sits there
         shrunk with it) and that backpack is never hidden again, so later
         flights are visible and attack. Pelican alone: no flash of the outside
         shot. Ledge drops: the alignment eases back after landing instead of
         snapping. Backpacks stay hidden through fast 180-degree turns.
  0.3.7  Guard dogs: their backpack is never hidden once the dog flies off (the
         dog is part of the backpack: hiding it shrank the dog and stopped its
         attacks). Pelican: at least 5 s of first person once aboard. Back on
         your ship the camera is found again within seconds (it could take 25 s).
         A teammate standing next to you is let go of sooner.
  0.3.6  Aim alignment holds its turn while you drop off a ledge (and 0.3 s
         after landing): no jitter over a run of drops. Includes 0.3.5.
  0.3.5  Mech View replaces Mech Aim: Cockpit (the old Turned) or Gun line (the
         exact aim line). Pelican in multiplayer: first person while you sit and
         wait for the others. Guard dog: once it flies off your backpack, that
         backpack is never hidden (the dog is attached to it). Picking you out of
         several Helldivers on the ship while running is quicker. The mod looks
         through the world's units in smaller steps (the walk-in stutter).
  0.3.4  Mech: Mech Aim While Firing removed (Mech Aim keeps "Turned" and "On the
         aim line (exact)"); the game's mech aim view is ignored: no zoom, no
         aim offsets. Hide Gear: the support weapon no longer shows when you
         climb, vault, dive or lie down, and fast turns pop less (a hand passing
         it, or a moment in front of you, must last 0.2 s). Pelican alone: the
         game camera at once when it cuts outside (no flash out the back).
  0.3.3  Mech: the exact aim line now holds while you fire either arm (left /
         right mouse, LT / RT) and 0.6 s after, instead of while aiming (in a
         mech those buttons fire). The setting is now Mech Aim While Firing.
  0.3.2  Mech: Mech Aim back to "Turned" by default; new Mech Aim While Aiming
         (default: on the exact aim line, so shots land on the reticle while you
         aim, then it blends back). The exact line sits 5 cm higher. Pelican:
         alone, no flash out the back while walking to your seat; the seat view
         starts once you sit still.
  0.3.1  Hide Gear: the weapon in your hands is never hidden (it vanished when
         looking down and to the left); the scope view no longer goes wrong
         (gear is simply shown while you look down a scope). Mech Aim: new
         "On the aim line (exact)" choice.
  0.3.0  Mech Aim (Vehicles group): by default the view now looks straight ahead
         and slides sideways onto the line the game aims along, so the mech no
         longer looks angled and the reticle still matches; "Turned" is the old
         behaviour. Pelican: climbing aboard no longer counts as take-off (only
         climbing once you are seated does).
  0.2.9  Hide Gear: a part hidden on your back (a rifle's scope) shows the moment
         it comes in front of you, also while you look down a scope.
  0.2.8  Destroyer: after the walk-in, first person in a second or two (the mod
         no longer watches the wrong cameras for 15 s). Warbond / Superstore
         pages give first person back sooner. Pelican: climbing into your seat
         no longer counts as take-off; the seat view lasts until it climbs away.
  0.2.7  Aim Alignment Weapon removed (it pulled the view about; Smart is used
         instead, also for anyone who had it set). Hide Gear: gear hidden on foot
         stays hidden on the FRV gun and in tank seats. Destroyer: first person
         after the walk-in and after Warbond / Superstore pages comes back
         sooner.
  0.2.6  FRV machine gun: its own offsets (FRV Gunner sliders, 30 cm up by
         default) and FRV Camera "Game camera driving or gunning"; getting onto
         and off the gun keeps first person. Pelican: sitting down no longer
         counts as take-off (the seat view now lasts until it lifts off).
         Destroyer: after the walk-in the right camera is found in seconds, not
         ~25 s. Hide Gear: hidden gear stays hidden lying down, diving and
         turning at valves or terminals; fewer pops on fast turns. Aim Alignment
         Weapon: only on foot and in passenger seats (no drift while driving),
         and it ignores smaller changes (less pull when idle).
  0.2.5  Destroyer: first person after the walk-in without a reset (the mod kept
         the walk-in's own camera and took it for a menu). On the ship only the
         war table forces the game camera; the other terminals follow Game Camera
         at Terminals. Pelican: first person in your seat while it is on the
         ground, and you can look around with the mouse or right stick; the game
         camera once it lifts off. Aim Alignment Weapon: no longer takes armour
         pieces or rocket parts for your weapon, and follows the middle of the
         last 0.4 s instead of every swing (no more pulling the view about).
         Getting into / out of more FRV seats and out of a tank keeps first
         person. Small parts on a hidden backpack stay hidden through fast turns.
  0.2.4  Super Destroyer: the ship is recognised again after a loading screen
         (0.2.3 checked only the first world it saw, so on the ship the walk-in
         wait, the Warbond / Superstore guard and the war table camera were all
         off). The walk-in waits up to 5 s for the camera to settle. A camera
         reset no longer leaves the mod watching the wrong camera for up to 30 s.
         Extraction: first person stays on boarding the Pelican; once the game
         cuts to its extraction shots you stay in your seat looking ahead.
         FRV: getting in and out of a seat keeps first person. Hide Gear: gear
         is told apart by shape (long and thin is a weapon, compact is a pack),
         so Backpack and Support Weapon hide the right things; known gear stays
         hidden through fast turns. Aim Alignment: new Weapon (experimental)
         choice.
  0.2.3  Controller: the D-pad double-tap shortcuts now need the left trigger held
         (LT + double tap), so a stratagem code with a double tap in it can no
         longer toggle first person. While LT is held the D-pad does not move in
         the settings panel. The camera reset is now a 2 s hold (was 3 s).
  0.2.2  The Destroyer is now recognised by its war table, not by the size of the
         world (small missions were taken for the ship, so their terminals got the
         game camera). On the ship: Warbond / Superstore previews use the game
         camera and are never taken for you (no more "waiting for your
         reinforcement" afterwards); the walk-in waits for the camera to settle.
         Tank and FRV passengers: left/right aim also lines up with where you
         shoot (side seats pointed outward). Hide Gear never touches anything
         bigger than a support weapon, and turns with less pop-in. Hide Gear is
         off by default.
  0.2.1  Destroyer: the war table (and the ship's terminals) always use the game
         camera; the walk-in at the start waits a second before first person.
         Tank: gunner 130 up by default, right/left sliders for every seat. Tank
         and FRV passengers shooting out: aim alignment uses a ground estimate
         below the seat, so aiming down no longer pulls the view right.
  0.2.0  Super Destroyer: when the engine's view camera does not point at the game
         camera (or points at one with no Helldiver near it), the mod watches the
         cameras near Helldivers and takes the one that turns when you look around
         (any of a unit's first four camera slots). A camera that has had no
         Helldiver in front of it for 8 s is dropped and found again.
  0.1.9  Tank Camera choice (first person / game camera / game camera when driving /
         when driving or gunning), like the FRV. Tank seats fixed (the gunner was
         taken for the driver, the driver for a passenger) with new defaults:
         driver 100 up, gunner 220 forward 110 up, passengers 10 forward 60 up.
         Safety: a game camera pose that is not a real one is never passed on, and
         a camera that keeps flipping is given back and found again.
  0.1.8  Aim alignment: left/right always lines up at the alignment distance, only
         up/down follows the ground. Looking down no longer turns the view to the
         right, and weapons aimed down a slope or off a cliff stay on the centre of
         the screen far better. In the air the alignment holds until you land (the
         jump-pack flick). A camera settling in after a drop no longer makes the mod
         let go of you. Tanks in first person: driver, gunner and passenger seats
         each have their own offsets. More diagnostics for the Destroyer.
  0.1.7  Head Smoothing is now centred on the tested setting: 0 is the default,
         up to +10 is smoother than before, down to -20 is off (your old value
         carries over). The "camera too far" check waits 3 s after any jump or
         hard landing.
  0.1.6  Picking your Helldiver: each one is scored by how well the game camera sits
         where it always sits for your own (about 3.2 m back, 0.55 m to the right;
         closer when aiming), so a teammate nearer the camera is no longer taken
         first, sprinting at the start of a match no longer delays it, and the
         Destroyer (camera further away) works. A big jump no longer counts as the
         camera being "too far". The panel sits at the top left, clear of the name
         plate. The defaults are the settings tested in game. The log notes the
         game build and why first person stops.
  0.1.5  First person on the Super Destroyer. The mod checks that the Helldiver it
         picked is yours: if the game camera does not follow it over your first
         8 m of movement, it lets go and picks again (teammates standing close
         can no longer take the camera for long; F7 / the controller reset still
         work). Hide Body removed (armour copies your Helldiver's pose every
         frame, so it could not work without touching your own skeleton).
  0.1.4  A hard landing after a big jump-pack drop stays in first person (it threw
         the camera back to third person). Looking straight down while walking no
         longer twists the view. The extraction terminal (whose game camera looks
         off to the side) faces the terminal. Backpacks no longer pop in while you
         turn; parts riding on a hidden backpack hide with it. The panel can be
         moved with a stick. A held camera-swing no longer sticks.
  0.1.3  Letting go of a scope returns straight to first person (no glide in from
         third person, no head flash). Head smoothing follows your body, so fast
         FRV driving and jump packs no longer leave the camera trailing. With a
         jump pack the aim alignment uses the ground you left (the view no longer
         dips to your body). Emplacements have their own offsets. Controller
         shortcut: L3 + R3 or a double tap on any D-pad direction. The panel draws
         on top of the HUD and warns that the D-pad reaches the game in a mission.
         Gear hiding measures against your chest (it never triggered before) and
         no longer needs the gear above a set height.
  0.1.2  Fixed: two lines down the sides of the screen after a while (Hide Gear
         switched a whole unit back on, which also showed meshes the game keeps
         hidden; gear is now shrunk away instead). Small pouches are no longer
         taken for a backpack. Separate mech and FRV/tank offsets. Head smoothing
         goes to 20. No ground guess for aim alignment in vehicles (the mech aim
         drifted). A sudden camera swing (FRV crash) is not followed. Mech state 26.
         Hide Body folds armour pieces away by their bones. Controller: hold for the
         settings panel, D-pad moves in it. Settings from 0.1.0/0.1.1 carry over.
  0.1.1  Controller shortcut and left-trigger aiming; camera measurements in the
         diagnostic log.

KNOWN LIMITS
  * Mechs: Mech View Cockpit looks slightly angled, to line up with the game's
    camera; Gun line aims exactly. The arm weapon that blocks part of the
    Gun line view can be cut away with the optional arm cut files.
  * Pickup markers drawn by the game drift in first person: the game keeps its
    camera offset in its own code, so a Lua mod cannot move it. The game's own
    icons cannot be hidden either; Precise Interaction Icons adds exact ones.
  * Aim Alignment: there is no ray cast for Lua mods, so Smart reads the
    distance from your gun. It measures up to about 15-20 m; beyond that the
    distance is an estimate (it hardly matters that far away). Grass and
    foliage can catch the game's own aim.
  * Walking backwards without your Helldiver turning round is not possible from
    a Lua mod anymore (not since the Easy Anti-Cheat update).
  * The blue jet of the hover pack cannot be hidden. Hidden gear loses its
    shadow. A backpack can pop into view on a very fast 180 degree turn.
  * After a mission the game camera can briefly follow a teammate; it fixes
    itself within a second or two (F7 resets if not). Back on your own ship
    after a friend's game, standing still, finding the camera can take ~13 s.
  * The stutter at the end of the ship walk-in is the game's own.
  * Hide Gear finds gear by shape; if something stays, turn on "Diagnostic Log"
    and send helldiver_pov.log.
  * Controller button names are looked up under several names; if your combo does
    not react, turn on Diagnostic Log: it lists your controller's button names.

LOG
  Chef Shared Loader:  %APPDATA%\Arrowhead\Helldivers2\helldiver_pov.log
  Boot Mod Loader:     %APPDATA%\Arrowhead\Helldivers2\helldiver_pov.log
  Settings (Boot):     %APPDATA%\Arrowhead\Helldivers2\helldiver_pov_settings.txt

THANKS
  To Th3chef and VeganSquid, for the loaders; to Th3ShadowDragon007 (First
  Person Perspective - HD2) and FAL9000 (Immersive First Person View), whose
  first-person mods gave the ideas for many of these features; and to
  DCtimeMods (Aim Fix for First Person Mods), for the idea behind Enemy
  Distance. Helldiver POV is its own code, built on its own probes of the game.
  The extra enemy kinds for Enemy Distance come from the enemy list of SHODAN
  Stat Editor (SHODAN, GPL-3.0, github.com/SHODAN-HORAI/SHODAN-Stat-Editor),
  matched to the units the game spawns.
