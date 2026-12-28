# Worldswitch

A small Mac app that runs a Minecraft server with one toggle. Friends can join from an iPhone, iPad, Android phone, Windows PC or Java Edition.

- **Toggle on:** the server runs whenever the Mac is awake. It pauses when you close the lid and carries on when you open it.
- **Toggle off:** the world is saved, and the server stays off until you turn it back on.
- Quitting the app doesn't stop the server. Only the toggle does.

## Build and install

You need macOS 14 or later and Apple's command line tools (`xcode-select --install`).

```bash
./build.sh
ditto build/Worldswitch.app /Applications/Worldswitch.app
```

## Set up

1. Open Worldswitch, accept the [Minecraft EULA](https://aka.ms/MinecraftEULA), and press **Set Up**. Minecraft's server software won't start unless the person running it accepts those terms.
2. Turn the toggle on.
3. Choose **Server → Players and Joining…** in the menu bar to see the address and add players.

Only people on the players list can join. If someone else tries, you can allow or ignore them in that window.

### Playing from different homes

The Wi-Fi address only works on your own network. For friends elsewhere, install [Tailscale](https://tailscale.com/download) on the Mac and on their device, and share the Mac with them. Worldswitch then shows the address they should use.

## What it installs

Setup downloads these from their official sources and checks each file's SHA-256 checksum:

- [Eclipse Temurin](https://adoptium.net) (Java), used only by Worldswitch
- [Paper](https://papermc.io), the newest version with a stable build
- [Geyser and Floodgate](https://geysermc.org), so phones, tablets and Bedrock players can join
- [ViaVersion](https://hangar.papermc.io/ViaVersion/ViaVersion), so newer game versions can join

Everything is kept in `~/Library/Application Support/Worldswitch`, including your world in `server/world`. A login item in `~/Library/LaunchAgents/app.worldswitch.server.plist` keeps the server running.

## Remove it

Turn the toggle off, then delete the app, the login item and the folder above. **Deleting the folder deletes your world**, so copy it first if you want to keep it.

## Current limits

- The app isn't notarized by Apple.
- There are no automatic backups or updates yet.
- While the server is on, the Mac doesn't go to sleep by itself with the lid open.

Not an official Minecraft product. Not approved by or associated with Mojang or Microsoft.
