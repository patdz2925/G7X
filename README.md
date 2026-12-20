# G7X Studio

Native iPhone photo darkroom engineered for the **Canon PowerShot G7 X Mark III** (20.1MP 1.0-inch stacked CMOS sensor, 24–100mm equiv `ƒ/1.8–2.8`, 14-bit `.CR3` RAW & JPEG).

Built in **100% native SwiftUI & Swift 6** for **iOS 18.0+** using only Apple frameworks (`SwiftUI`, `PhotosUI`, `PhotoKit`, `CoreImage`, `Metal`, `ImageIO`, `SwiftData`, `Security`). Zero third-party SDKs, zero paid developer entitlements — ready to sideload onto your iPhone with **Sideloadly** and a free Apple ID.

---

## Installing on Your iPhone with Sideloadly (No Paid Apple Developer Account)

1. **Download the Unsigned `.ipa` from GitHub Actions**:
   - Open this repository on GitHub and click the **Actions** tab.
   - Select the latest successful **Build IPA** workflow run.
   - Under **Artifacts** at the bottom of the run summary, click **`G7XStudio-ipa`** to download the zip, then extract **`G7XStudio.ipa`**.
2. **Prepare Your iPhone (One-Time Setup)**:
   - On your iPhone (iOS 18+), go to **Settings → Privacy & Security → Developer Mode** and toggle **Developer Mode** ON (your iPhone will reboot and ask to confirm).
3. **Sideload with Sideloadly**:
   - Install and open **[Sideloadly](https://sideloadly.io/)** on your Mac or Windows PC (on Windows, ensure the non-Microsoft-Store web installers of iTunes and iCloud are installed).
   - Connect your iPhone via USB cable and tap **Trust** on the iPhone if prompted.
   - Drag **`G7XStudio.ipa`** into the IPA slot in Sideloadly.
   - Enter your **free Apple ID** email address and click **Start** (enter your password and 2FA code if signing in for the first time).
4. **Trust Your Developer Certificate**:
   - Once Sideloadly finishes installing, open **Settings → General → VPN & Device Management** on your iPhone.
   - Tap your Apple ID under **Developer App** and tap **Trust**.
5. **7-Day Free Signing Refresh Tip**:
   - Free Apple ID certificates expire every **7 days** (or enable Sideloadly's automatic Wi-Fi refresh daemon).
   - **Do not uninstall G7X Studio before refreshing** — simply re-install `G7XStudio.ipa` over the existing app with the same Apple ID in Sideloadly. Your SwiftData non-destructive edit stacks, imported CR3/JPEG files, custom presets, and Keychain API key remain completely intact.

---

## Free Apple ID Limitations & Built-In Alternatives

G7X Studio declares **zero paid entitlements** (no iCloud, no CloudKit, no Push Notifications, no App Groups, no Keychain Access Groups) so free Apple ID signing in Sideloadly succeeds out of the box:

| Paid Entitlement Limitation | Built-In Free Alternative in G7X Studio |
| --- | --- |
| **No iCloud / CloudKit sync** for custom presets across devices | **Studio Settings → Custom Presets Backup**: Export and import all user presets as a portable `G7XStudio-Presets.json` file via Files or Share Sheet. |
| **No Photo Editing Extension / App Group** inside Apple's system Photos app | Full **non-destructive SwiftData parameter catalog** inside G7X Studio + full-resolution **Save to Photos** / **Share Sheet** export that preserves your original Canon EXIF metadata without overwriting originals. |
| **No `keychain-access-groups` entitlement** | Uses standard per-app `kSecClassGenericPassword` (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`) which works with free Sideloadly signing without needing an entitlements plist. |

---

## Features

### Import & Canon EXIF Metadata (`ImageIO` + `CIRAWFilter`)
- **Multi-Select Photos Library (`PhotosPicker`)**: Custom `ImportedPhotoFile: Transferable` prioritizes `UTType.rawImage` before transcoded formats so Canon `.CR3` RAW assets retain their original sensor bytes.
- **Files / SD Card Importer (`.fileImporter`)**: Directly import `.CR3`, `.DNG`, `.JPEG`, `.HEIC`, and `.PNG` files from an SD card reader or Canon Camera Connect folder.
- **EXIF Shot Inspector**: Displays camera model, lens, format badge (`CR3 RAW` / `HEIC` / `JPEG`), **ISO**, **shutter speed**, **aperture**, **optical focal length**, **35mm-equivalent focal length** (with automatic `2.727×` 1.0-inch sensor fallback for G7 X shots), **resolution**, **capture date**, and **file size**.

### Non-Destructive GPU Core Image Pipeline (`Pipeline/CoreImagePipeline.swift`)
Interactive previews decode at downscaled screen resolution (`≤1500px`) inside `PreviewRenderActor` for 60fps Metal slider response, while exports evaluate at full 20.1MP (`5472×3648`) with `cacheIntermediates: false` so Core Image tiles large renders safely without memory spikes:
1. **Source Decode (`CIRAWFilter`)**: Enables embedded Canon 24–100mm lens distortion/vignette correction and feeds Luminance NR, Color NR, and Sharpness directly into the RAW demosaic stage.
2. **Light**: Exposure (`±3.0 EV` via `CIExposureAdjust`), Highlights & Shadows (`CIHighlightShadowAdjust`), 5-point spline Tone Curve for Whites, Blacks & Matte Fade (`CIToneCurve`), and Contrast (`CIColorControls`).
3. **Color & 8-Channel HSL**: White balance Temperature & Tint (`CITemperatureAndTint`), skin-safe `CIVibrance`, Saturation, and an **8-channel per-color HSL mixer** (Red, Orange, Yellow, Green, Aqua, Blue, Purple, Magenta) evaluated in a single GPU pass via a cached `32×32×32` 3D Color Cube (`CIColorCubeWithColorSpace`).
4. **Effects & Split-Toning**: Luminance-masked `CISoftLightBlendMode` passes tinting highlights and shadows independently, matte black-point Fade, and `CIVignette`.
5. **Detail**: Chroma noise reduction (`CIColorBlendMode` Gaussian pass preserving 100% sharp luminance edges), `CINoiseReduction`, local-contrast Clarity (`CIUnsharpMask` / soft diffusion), `CISharpenLuminance`, and organic monochrome film Grain (`CIRandomGenerator` + `CISoftLightBlendMode`).
6. **Geometry**: Crop with aspect ratios (`1:1`, `4:5`, `3:2` native G7X, `16:9`, `Free` + Portrait/Landscape toggle), interactive Rule-of-Thirds drag handles, 90° rotate, horizontal/vertical flip, and `-45°…+45°` Straighten with automatic inscribed-rectangle zoom.
7. **Live Tools**: 64-bin RGB + Luminance viewfinder histogram, tonal Auto-Enhance, press-and-hold on the photo for instant **Before / After**, and persistent 50-step **Undo / Redo** saved in SwiftData.

### Canon-Style Presets & EXIF Auto-Suggest
All presets apply editable slider stacks with a **0–100% Strength slider**:
- **Canon Punch** — Warm, punchy DIGIC-inspired color science.
- **Vlog Pop** — Bright, clean, lifted shadows for 24mm `ƒ/1.8` G7X shots.
- **Soft Film** — Faded matte blacks, subtle split-toning, and gentle 35mm grain.
- **Night Clean** — High-ISO 1.0-inch sensor luminance/color noise reduction + shadow recovery.
- **Portrait Glow** — Soft local contrast and warm flattering skin luminance.
- **Mono** — Silver-halide black & white with punchy midtone clarity and subtle grain.
- **Custom User Presets** — Save your own presets and back them up as JSON.
- **EXIF Auto-Suggest** — Automatically suggests a preset tuned to the shot's EXIF (for example, `ISO ≥ 1600` recommends **Night Clean** and scales noise reduction upward for ISO 3200 / 6400 / 12800).

### Batch Editing & Full-Resolution Export
- **Copy & Paste Edits**: Copy the parameter stack from one photo and paste onto single or multiple selected photos (with an optional toggle to include Crop & Geometry).
- **Batch Apply Preset**: Select multiple photos in the Library grid and apply any Canon or custom preset at 0–100% strength.
- **Full-Resolution Export**: Export single or batch photos as **JPEG**, **HEIC**, or **PNG** with a compression quality slider (`15%–100%`), **Save to Photos** or **Share Sheet**, with original Canon EXIF/TIFF/GPS metadata preserved.

### Optional Gemini AI Suggest (Off by Default)
- G7X Studio works 100% offline with zero account or API key.
- Optionally paste a Gemini API key in **Studio Settings** (saved in local iOS Keychain).
- Tapping **AI Suggest** sends **only a downscaled 768px preview JPEG** (stripped of GPS and filename) + basic shooting EXIF to `gemini-2.5-flash` and applies returned JSON slider values as an editable starting point, handling offline mode, HTTP 429 rate limits, and errors gracefully.

---

## Building Locally & CI Workflows

- **Local Xcode Build**:
  ```bash
  brew install xcodegen
  xcodegen generate
  open G7XStudio.xcodeproj
  ```
- **GitHub Actions**:
  - [`.github/workflows/build.yml`](.github/workflows/build.yml) — Generates `G7XStudio.xcodeproj` via XcodeGen on `macos-latest`, compiles a Release `iphoneos` build without code signing, and uploads **`G7XStudio.ipa`** (`G7XStudio-ipa`).
  - [`.github/workflows/screenshots.yml`](.github/workflows/screenshots.yml) — Boots the latest iPhone Simulator on `macos-latest`, seeds Canon G7 X Mark III sample shots (`-loadSampleData -noAnimation`), captures all 11 screens (`library`, `batch`, `editor-light`, `editor-color`, `editor-detail`, `editor-effects`, `editor-crop`, `editor-presets`, `exif-info`, `export`, `settings`), and uploads **`screenshots`**.
