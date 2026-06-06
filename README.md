# CFW Mihomo Installer

PowerShell installer for replacing the bundled Clash for Windows core with
[mihomo](https://github.com/MetaCubeX/mihomo).

This keeps the Clash for Windows UI while using a newer mihomo core, which can
run modern Mihomo/Clash.Meta proxy types such as AnyTLS, Hysteria2, TUIC, VLESS,
WireGuard, and newer DNS features when your profile YAML supports them.

## What It Does

- Finds the Clash for Windows install directory.
- Downloads the latest `MetaCubeX/mihomo` Windows release from GitHub.
- Uses the `amd64-compatible` build by default on x64 Windows.
- Backs up the original `clash-win64.exe`.
- Replaces the bundled core with mihomo while keeping the filename expected by CFW.
- Disables CFW's random controller port for old UI compatibility.
- Sets the controller to `127.0.0.1:9090` with an empty secret.
- Syncs the controller config to both:
  - `%USERPROFILE%\.config\clash\config.yaml`
  - `%USERPROFILE%\.config\mihomo\config.yaml`

## Usage

Exit Clash for Windows completely first, including the tray icon.

```powershell
powershell -ExecutionPolicy Bypass -File .\Install-CFW-Mihomo.ps1
```

If Clash for Windows is still running and you want the script to stop it:

```powershell
powershell -ExecutionPolicy Bypass -File .\Install-CFW-Mihomo.ps1 -ForceStop
```

If CFW is installed somewhere unusual:

```powershell
powershell -ExecutionPolicy Bypass -File .\Install-CFW-Mihomo.ps1 -InstallPath "D:\Clash for Windows" -ForceStop
```

For ARM64 Windows:

```powershell
powershell -ExecutionPolicy Bypass -File .\Install-CFW-Mihomo.ps1 -Arch arm64
```

## Verifying

After restarting Clash for Windows, test the controller:

```powershell
Invoke-RestMethod http://127.0.0.1:9090/version
```

Expected output should include:

```json
{
  "meta": true,
  "version": "v1.x.x"
}
```

## AnyTLS

Mihomo supports AnyTLS through raw YAML profiles using:

```yaml
type: anytls
```

See [`cfw-anytls-profile-template.yaml`](./cfw-anytls-profile-template.yaml) for
a minimal example.

Older Clash for Windows UI and subscription converters may not understand
`anytls://` share links. Use raw Mihomo YAML subscriptions or an external
converter that outputs Mihomo-compatible YAML.

## Rollback

The installer creates a backup next to the original core:

```text
clash-win64.exe.bak-YYYYMMDD-HHMMSS
```

Exit Clash for Windows, then copy the backup over `clash-win64.exe`.

## Notes

- Clash for Windows itself is discontinued and its original source is not
  practically maintained. This project is a runtime core replacement, not a CFW
  source-code fork.
- Some labels in the CFW UI may still say "Clash"; check the logs or
  `/version` API to confirm mihomo is running.
- This tool does not include subscriptions, nodes, or provider-specific parser
  rules.

