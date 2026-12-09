# 0005: AeroSpace replaced by Rift, Hyperkey by Karabiner-Elements

Written 2026-12-09 on the main Mac. The window manager is now Rift
(`.config/rift/config.toml`); `.aerospace.toml` is gone and SketchyBar's
workspace item queries `rift-cli` instead of `aerospace`. Caps Lock → Hyper
now comes from Karabiner-Elements (`.config/karabiner/karabiner.json`):
Hyperkey adds its modifiers after Rift has already read the key, so no Hyper
binding ever fires with it.

## Steps

1. Pull and restow so the dangling `~/.aerospace.toml` link disappears:

   ```bash
   cd ~/dotfiles && stow -R .
   ```

2. Remove AeroSpace (quitting it also stops it fighting Rift over the hotkeys):

   ```bash
   osascript -e 'quit app "AeroSpace"'
   brew uninstall --cask aerospace
   brew untap nikitabobko/tap
   ```

   If AeroSpace still shows up under System Settings → General → Login Items,
   remove it there.

3. Remove Hyperkey: quit it from its menu (or `osascript -e 'quit app
   "Hyperkey"'`), move `/Applications/Hyperkey.app` to the Trash, and remove
   it from Login Items if it is listed.

4. Install Karabiner-Elements (asks for the sudo password) and open it once:

   ```bash
   brew install --cask karabiner-elements
   open -a Karabiner-Elements
   ```

   Approve what it asks for: the driver extension under System Settings →
   General → Login Items & Extensions → Driver Extensions, and Input
   Monitoring for `karabiner_grabber` / Karabiner-Core-Service. Caps Lock acts
   as Hyper once both are on. If the setup asks for the keyboard type, pick
   ISO (German layout); `karabiner.json` already says `iso`.

5. Install Rift and start it at login:

   ```bash
   brew install acsandmann/tap/rift
   rift service install && rift service start
   ```

   Grant Rift Accessibility access when macOS asks (System Settings → Privacy &
   Security → Accessibility), then `rift service restart`.

6. Give this Mac's built-in display its 10pt top gap. The config only knows the
   main Mac's display UUID; without an entry the built-in display gets the
   external-monitor gap of 49. Get the UUID:

   ```bash
   rift-cli query displays | grep -o '"name":"Built-in[^"]*"\|"uuid":"[^"]*"'
   ```

   and add a block next to the existing one in `.config/rift/config.toml`:

   ```toml
   [settings.layout.gaps.per_display."<UUID>".outer]
   top = 10
   left = 10
   bottom = 10
   right = 10
   ```

   Commit that change so both Macs share it.

7. Reload the bar: `sketchybar --reload`. Workspace 1 should show the app
   icons of the windows on it.

Rift starts with every open window on workspace 1; move them where you want
them with `Hyper+Shift+1..6`.

## Mark done

```bash
~/dotfiles/.claude/hooks/pending-migrations.sh done 0005-aerospace-to-rift
```
