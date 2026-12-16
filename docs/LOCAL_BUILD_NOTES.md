# Local build notes (arm64 Android / Termux device)

This device is aarch64; Google's x86_64 SDK/NDK binaries can't run natively. The
system qemu-user binfmt uses a default CPU without AVX, so `aapt2`/`aidl`/
`zipalign`/`cmake`/`ninja` and the NDK llvm tools crash with SIGILL, and qemu's
`-cpu max` can't be inherited across a binary's self-exec (clang's `-cc1`).

## Working solution: box64

Install box64 (`apt-get install -y box64`) — an aarch64→x86_64 JIT (Dynarec) that
needs no host AVX and re-enters itself correctly on child `execve`, which fixes
the clang `-cc1` problem that plain qemu couldn't.

Every x86_64 ELF in these dirs is shimmed with a wrapper script
(`<name>` → `<name>.real` is the real binary):

- `build-tools/36.0.0` (aapt, aapt2, aidl, zipalign, …)
- `cmake/3.22.1/bin` (cmake, ninja, ctest, cpack)
- `ndk/28.2.13676358/toolchains/llvm/prebuilt/linux-x86_64/bin` (all 38+ tools)

Wrapper pattern (see `/data/local/tmp/opencode/boxshim.sh`):

```sh
#!/bin/sh
d=<bindir>
exec env PATH="$d:$PATH" \
  BOX64_LD_LIBRARY_PATH=/data/local/tmp/opencode/x86libs/sysroot/usr/lib/x86_64-linux-gnu \
  box64 "$d/.box/<name>" "$@"
```

`.box/<name>` is a symlink to the real binary so the guest sees the right
`argv[0]` filename (lld dispatches ld.lld/ld64.lld/wasm-ld on it; clang
dispatches C vs C++ on clang/clang++). `PATH` is prepended so clang finds the
NDK's ld.lld instead of Termux's aarch64 one.

`BOX64_LD_LIBRARY_PATH` points at an assembled x86_64 lib dir
(`/data/local/tmp/opencode/x86libs/sysroot/usr/lib/x86_64-linux-gnu`: libz from
the debian `zlib1g` amd64 deb, libstdc++/libgcc from the proot rootfs).

The aapt2 override lives in the **machine-local** `~/.gradle/gradle.properties`
(`android.aapt2FromMavenOverride=/data/local/tmp/android-sdk/build-tools/36.0.0/aapt2`),
*not* in the repo — committing it broke CI. `android/gradle.properties` in git only
has portable settings. `android/settings.gradle.kts` uses AGP 9.1.1 (Flutter 3.50 min).

## Verified on this device

- `dart analyze` — no issues
- `flutter build web --debug` ✓, `flutter build web --release --wasm` ✓
- `flutter build apk --debug` ✓ (via box64 shims; NDK compile under box64
  Dynarec is slow but works — see build logs)

On normal x86_64 machines none of this is needed; CI
(`docs/ci-workflow.yml`) builds APK + web there.
