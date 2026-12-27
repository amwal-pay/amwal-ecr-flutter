# AmwalECR Flutter example (package nested)

Sample till app for `amwal_ecr`, nested under this package so CI and
contributors always exercise the working tree:

```yaml
amwal_ecr:
  path: ../
```

Platforms: **Android**, **iOS**, and **Windows** (Wi‑Fi + Web Service; USB
cable and app to app are Android-only).

A sale can carry **custom fields**: **Add field** adds a label/value row (up
to 10; labels may repeat), shown by the terminal in that order. Once there is a
row, **Custom fields shown on** picks where all of them go — **Default (card
screen)** (no `printAt` sent), **Card screen** (`1`, under the amount on the
card-reading screen), **Receipt** (`2`, just above the MERCHANT COPY /
CUSTOMER COPY label) or **Both** (`3`). The form checks them before sending.
Not offered for app to app.

Sale, void and refund have an optional **Result screen (seconds)** field, 1 to
60: how long the terminal keeps the result up before it goes back to idle.
Blank keeps the terminal's 15 seconds. **Manual settlement** uses the same field
for the settlement summary.

On an approved **app-to-app** result the outcome dialog offers **Print
receipt**: the till builds a bilingual 384 px PNG (≤ 15 MB) from the operation
(`lib/print/`) and calls `EcrTerminal.printReceipt`. The payment app’s status
and message come back in a **Print receipt** popup (not a snackbar). Wi‑Fi /
USB / Web Service never show that button.

Launcher / home-screen name: **ECR Flutter** (Android `android:label`, iOS
`CFBundleDisplayName`).

**iOS sign-on and close-receipt** work against the local plugin path (Wi‑Fi).
Published pub.dev `0.3.1` still stubs iOS `signOn`. Keep `amwal_ecr: path: ../`
(or the sibling path in `AmwalECR-flutter-example`) for `0.3.2+` hosts
(`signOn` + `closeReceipt`), `0.3.3` app-to-app `printReceipt`, and `0.5.0`
**Manual settlement** (a button under Start transaction over Wi‑Fi, USB cable,
app to app, and Web Service; it asks the cashier to confirm, then shows the
batch totals). Web Service posts `/Ecr/settle`.

## Run

```bash
cd example
flutter pub get
flutter run              # default device
flutter run -d windows   # Windows host only
flutter run -d android
flutter run -d ios
```

`flutter run -d windows` / `flutter build windows` work **only on a Windows
machine** (or Codemagic). They cannot run on macOS or Linux.

## Windows setup

### What Windows supports

| Mode                   | Windows                              |
| ---------------------- | ------------------------------------ |
| App to app             | ✘ — Android only                     |
| Wi‑Fi (TCP, port 9100) | ✔                                    |
| Web Service (Hub REST) | ✔                                    |
| USB cable              | ✘ — typed unsupported (Android only) |
| Bluetooth              | ✘                                    |

`amwal_ecr` itself uses a pure-Dart Windows host — no extra ECR native plugin.
The example still depends on `flutter_secure_storage`, which **does** build a
native Windows plugin and needs Visual Studio ATL (below).

### Windows Visual Studio (required)

Without **C++ ATL**, MSBuild fails with a truncated error that ends in:

```text
…\flutter_secure_storage_windows_plugin.vcxproj]
No such file or directory
```

(often the real missing pieces are `atlstr.h` / `atls.lib`).

1. Open **Visual Studio Installer** → **Modify** on VS 2022
2. Workload: **Desktop development with C++**
3. Individual components: **C++ ATL for latest v143 build tools (x86 & x64)**
   (plus the Windows 10/11 SDK Flutter uses)
4. Clean and rebuild:

```bat
cd example
flutter clean
rmdir /s /q build
flutter pub get
flutter doctor -v
flutter run -d windows
```

Also keep the project on local **NTFS** (not OneDrive-only sync, a network
share, or a ReFS Dev Drive) so plugin symlinks under
`windows\flutter\ephemeral\.plugin_symlinks` can be created.

If Debug still fails after ATL is installed:

```bat
flutter run -d windows --release
```

### Firewall and network

Allow the app for outbound TCP to the terminal and HTTPS to the Hub. The PC and
POS terminal must route to each other (guest Wi‑Fi with client isolation will
not work).

## Live config (`--dart-define`)

Seeds fill **empty** secure-storage / preference slots and can register one
terminal when the list is empty — they never overwrite saved values.

| Define                                          | Purpose                                           |
| ----------------------------------------------- | ------------------------------------------------- |
| `ECR_ENVIRONMENT`                               | `SIT` / `UAT` / `PROD`                            |
| `ECR_WIFI_SECURE_HASH_KEY`                      | Wi-Fi signing secret (hex)                        |
| `ECR_WS_SECURE_HASH_KEY`                        | Web Service signing secret (hex)                  |
| `ECR_LIVE_MODE`                                 | `wifi` (default) or `webService`                  |
| `ECR_LIVE_SERIAL`                               | Serial for the seeded terminal (required to seed) |
| `ECR_LIVE_TERMINAL_NAME`                        | Display name (default `Live terminal`)            |
| `ECR_LIVE_IP` / `ECR_LIVE_PORT`                 | Wi-Fi address (port default `9100`)               |
| `ECR_LIVE_MERCHANT_ID` / `ECR_LIVE_TERMINAL_ID` | Web Service ids                                   |

```bash
flutter run -d windows \
  --dart-define=ECR_ENVIRONMENT=SIT \
  --dart-define=ECR_WIFI_SECURE_HASH_KEY=<hex> \
  --dart-define=ECR_LIVE_MODE=wifi \
  --dart-define=ECR_LIVE_SERIAL=SN123 \
  --dart-define=ECR_LIVE_IP=192.168.1.50 \
  --dart-define=ECR_LIVE_PORT=9100
```

## Secure hash keys

The example owns persistence via `EcrSimulatorSettings` and
`flutter_secure_storage` (Keychain / Keystore / Windows credential store).
Transactions use `EcrSessions.open`.

## Codemagic

Windows release builds of this nested example are the `example-windows`
workflow in the package root `codemagic.yaml` (tag `example-windows-*` or
branch `release/example`). Artifact: zipped `Release` runner folder.

```bash
git tag example-windows-1 && git push origin example-windows-1
```

## Tests

```bash
flutter test
```

Signing placeholders: `test/support/ecr_test_configs.dart` (`lan` /
`lanOther` / `webService`). Never commit real Amwal keys.
