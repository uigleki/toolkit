# toolkit

My setup for devices Nix doesn't manage: Windows work machines and Android.

Linux is fully declared in [dotfiles](https://github.com/uigleki/dotfiles).

## Windows Setup

1. From a normal (non-admin) PowerShell, run [setup.ps1](setup.ps1):

   ```powershell
   iwr -useb https://raw.githubusercontent.com/uigleki/toolkit/main/setup.ps1 | iex
   ```

2. Reboot and run it again, to install [NixOS-WSL][nixos] now that WSL works
3. By hand:
   - [Optimizer][optimizer], with the settings below
   - Disable CABC (Content Adaptive Brightness Control), if the screen dims on its own

Keep everything up to date with `winget upgrade --all`.

[optimizer]: https://github.com/hellzerg/optimizer/releases/latest
[nixos]: https://github.com/nix-community/NixOS-WSL/releases/latest

### Optimizer

- General
  - System
    - Optimize Performance
    - Disable Error Reporting
    - Disable Sticky Keys
  - Apps
    - All except Mozilla
  - Privacy
- Windows 11
  - Windows Update
  - Privacy
    - All except Enhance Privacy

## Firefox extensions

- [uBlock Origin](https://addons.mozilla.org/en-US/firefox/addon/ublock-origin/)
- [Tab Stash](https://addons.mozilla.org/en-US/firefox/addon/tab-stash/)

## VS Code

The script applies [the settings](configs/vscode-settings.json) and installs the theme and Error Lens. Per language, as needed:

- C#: ms-dotnettools.csharp
- Python: ms-python.python, ms-toolsai.jupyter
- PowerShell: ms-vscode.powershell
- Others: mechatroner.rainbow-csv, tombi-toml.tombi

## Android

| Category          | Software                 |
| ----------------- | ------------------------ |
| 2FA               | Aegis Authenticator      |
| Dictionary        | 欧路词典                 |
| Downloader        | Download Navi            |
| FOSS              | F-Droid                  |
| File Manager      | MiXplorer                |
| Live Wallpaper    | Muzei Live Wallpaper     |
| Markdown Editor   | Markor                   |
| Music Player      | APlayer                  |
| Music Recognition | Shazam                   |
| Outdoor Tools     | Trail Sense              |
| Torrent           | LibreTorrent             |
| Weather           | [Breezy Weather][breezy] |

[breezy]: https://breezy-weather.github.io/fdroid-repo/fdroid/repo

## License

[CC BY-SA 4.0](LICENSE)
