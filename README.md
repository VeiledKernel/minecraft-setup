# My Minecraft setup

Installs my whole Minecraft 1.21.1 (NeoForge 21.1.268) setup on any 64-bit Windows 10 or 11 PC. It checks what the PC already has first, then adds only what is missing.

| File | What it does |
|---|---|
| **install.bat** | Checks the PC and installs the setup |
| **backup.bat** | Saves your current mods, settings and waypoints |
| **remove.bat** | Deletes the setup from a shared PC |

## Install

1. On this page, click **Code → Download ZIP**.
2. Right-click the ZIP, choose **Extract All**, and open the extracted folder.
3. Double-click **install.bat**. If Windows warns about an unknown file, click **More info → Run anyway**.
4. When Prism Launcher opens, sign in with the Microsoft account that owns Minecraft: Java Edition.
5. Select **My Minecraft 1.21.1** and press **Launch**.

If a download fails, run **install.bat** again. It continues where it stopped.

## What it checks

| It looks for | If the PC has it | If not |
|---|---|---|
| Prism Launcher 9 or newer | Uses it and leaves its other instances and settings alone | Adds its own copy in `C:\Users\<you>\Games\PrismLauncher` |
| Java 21 and Minecraft 1.21.1 | Prism uses them | Prism downloads them on the first launch |
| Each mod, resource pack and shader | Copies it from another Minecraft on the PC | Downloads it from Modrinth |
| Memory | Sets Minecraft's limit to suit the PC | |
| Disk space and internet | Continues | Stops before changing anything |

To add a separate Prism even if the PC has one, run `install.bat -OwnCopy` from a Command Prompt.

## Save your changes

Close Minecraft and run **backup.bat**. Then upload the new `my-minecraft.mrpack` here to replace the old one.

**Never upload `PRIVATE-my-waypoints.zip`.** It shows where your bases are. Keep it on a USB drive or in your own cloud storage, and put it next to install.bat to restore your waypoints.

## Before leaving a shared PC

1. Run **backup.bat** if you changed anything, and save the files somewhere else.
2. Close Minecraft and Prism, then run **remove.bat**.
3. If the PC already had Prism, your login stays in it. Open Prism, go to **Manage Accounts** in the account menu, and remove yours.
## What's inside

**Mods:** [AmbientSounds](https://modrinth.com/mod/ambientsounds), [AppleSkin](https://modrinth.com/mod/appleskin), [Chat Heads](https://modrinth.com/mod/chat-heads), [Dynamic FPS](https://modrinth.com/mod/dynamic-fps), [Entity Culling](https://modrinth.com/mod/entityculling), [Entity Model Features](https://modrinth.com/mod/entity-model-features), [Entity Texture Features](https://modrinth.com/mod/entitytexturefeatures), [Euphoria Patches](https://modrinth.com/mod/euphoria-patches), [FerriteCore](https://modrinth.com/mod/ferrite-core), [ImmediatelyFast](https://modrinth.com/mod/immediatelyfast), [Inventory Profiles Next](https://modrinth.com/mod/inventory-profiles-next), [Iris](https://modrinth.com/mod/iris), [Jade](https://modrinth.com/mod/jade), [Modefite](https://modrinth.com/mod/modefite-item-definition-backport), [ModernFix](https://modrinth.com/mod/modernfix), [Mouse Tweaks](https://modrinth.com/mod/mouse-tweaks), [Shulker Box Tooltip](https://modrinth.com/mod/shulkerboxtooltip), [Sodium](https://modrinth.com/mod/sodium), [Sound Physics Remastered](https://modrinth.com/mod/sound-physics-remastered), [Subtle Effects](https://modrinth.com/mod/subtle-effects), [Xaero's Minimap](https://modrinth.com/mod/xaeros-minimap), [Xaero's World Map](https://modrinth.com/mod/xaeros-world-map), [Zume](https://modrinth.com/mod/zume), plus the libraries they need.

**Resource packs:** [Better Leaves](https://modrinth.com/resourcepack/better-leaves), [Enchantment Outlines](https://modrinth.com/project/A32gwfe8), [Fancy Crops](https://modrinth.com/resourcepack/fancy-crops), [Fresh Animations](https://modrinth.com/resourcepack/fresh-animations) with its [Extensions](https://modrinth.com/resourcepack/fresh-animations-extensions) and [Player](https://modrinth.com/resourcepack/fa-player-extension) packs, [Icon Fresh](https://modrinth.com/resourcepack/icon-fresh), [Low On Fire](https://modrinth.com/resourcepack/low-on-fire).

**Shader:** [Complementary Reimagined](https://modrinth.com/shader/complementary-reimagined) with Euphoria Patches.

**Settings:** controls, video options, resource pack order, mod settings and the server list.

No mod files are stored here. The installer downloads each one from Modrinth and Prism Launcher from its official GitHub page, and checks every file before using it. Logins, chat logs and map data are not included. All mods belong to their own authors.
