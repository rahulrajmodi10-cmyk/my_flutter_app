# Local build notes (arm64 Android / Termux device)

This device is aarch64; Google's x86_64 SDK/NDK binaries run through qemu-user
whose default CPU lacks AVX, so `aapt2`/`aidl`/`zipalign`/`cmake`/`ninja` and the
NDK llvm tools crash with SIGILL. Workaround used here:

- Installed SDK to `/data/local/tmp/android-sdk` (platforms;android-36,
  build-tools;36.0.0, cmake;3.22.1, ndk;28.2.13676358).
- Shimmed every x86_64 ELF in `build-tools/36.0.0`, `cmake/3.22.1/bin`, and the
  NDK `llvm/prebuilt/linux-x86_64/bin` with a wrapper script:
  `exec env PATH="<bindir>:$PATH" LD_LIBRARY_PATH=<sysroot>/usr/lib/x86_64-linux-gnu qemu-x86_64 -cpu max -L <sysroot> -0 <name> <name>.real "$@"`
  (`-0` keeps argv[0] so lld still dispatches as ld.lld; PATH prepend stops clang
  picking up Termux's aarch64 ld.lld).
- x86_64 sysroot assembled at `/data/local/tmp/opencode/x86libs/sysroot`
  (glibc from host, libz from debian zlib1g amd64 deb, libstdc++/libgcc from the
  proot rootfs).
- `android/gradle.properties` sets `android.aapt2FromMavenOverride` to the
  shimmed aapt2; `android/settings.gradle.kts` uses AGP 9.1.1 (Flutter 3.50 min).

Known remaining blocker: the NDK clang driver re-execs itself for `-cc1`, and
the host binfmt qemu drops `-cpu max` on re-exec → SIGILL. Until that is solved,
build APKs on x86_64 (CI workflow) — web builds (`flutter build web`,
`--release --wasm`) work fine on this device.

Verified here: `dart analyze` clean; `flutter build web --debug` ✓;
`flutter build web --release --wasm` ✓.
