# Module map

`main.tg` is the only entry point of the APK library. `app/core` has no
Android calls; everything under `app/platform` does.

| File | What it does |
| --- | --- |
| `main.tg` | Entry of libapp.so: binds the native methods of the generated classes. |
| `agent/main.tg` | The gateway agent, packaged as lib/<abi>/libdaomai_agent.so. |
| `app/core/agent/base64.tg` | Standard base64 with padding, for command output in RPC replies. |
| `app/core/agent/file_policy.tg` | Which paths the gateway may touch: shared storage and /data/local/tmp, without `..`, and never the agent's own pin and key. |
| `app/core/auto/command.tg` | Parsing request lines and writing replies. |
| `app/core/auto/gesture.tg` | The path of a human-looking swipe (30 % / 40 % / 30 %). |
| `app/core/auto/json.tg` | The little JSON the daemon needs: parsing selectors, writing replies. |
| `app/core/auto/selector.tg` | uiautomator2-style selectors and the -layout field filter. |
| `app/core/protocol/gateway.tg` | Agent <-> gateway messages: the envelope, the control-stream framing and the header in front of every access unit. |
| `app/core/protocol/wire.tg` | The part of protobuf the gateway protocol uses: varints and length-delimited fields. |
| `app/core/video/scr_options.tg` | `key=value` options of the video server (version 4.1-daomai). |
| `app/core/video/scr_pointers.tg` | Turns single touch messages into Android motion events: the pointer list, multi-touch actions and the mouse button sequence. |
| `app/core/video/scr_protocol.tg` | Control messages from the PC, all big-endian. |
| `app/core/video/scr_size.tg` | The encoded video size: the display's aspect ratio first, on the encoder's alignment, no larger than asked. |
| `app/core/vision/find.tg` | findimage and findcolor over raw RGBA pixels (no Android types). |
| `app/platform/android/base/platform_jni.tg` | The process-wide JNI handle and the few JNI calls android.jni does not cover. |
| `app/platform/android/base/shell.tg` | Running a shell command and reading what it prints. |
| `app/platform/android/base/shell_context.tg` | A Context whose package matches the shell uid this process runs as. |
| `app/platform/android/base/unix_socket.tg` | Abstract-namespace Unix sockets (bionic). |
| `app/platform/android/components/components.tg` | The installed app's components: torch, numbered wallpaper, keyboard. |
| `app/platform/android/daemon/cli.tg` | The one-shot verbs run through app_process. |
| `app/platform/android/daemon/commands.tg` | What each request line of the daemon does. |
| `app/platform/android/daemon/server.tg` | The `daomai` daemon: one client, one request line, one reply line. |
| `app/platform/android/device/bitmap.tg` | android.graphics.Bitmap: decoding templates, reading pixels, writing PNG. |
| `app/platform/android/device/clipboard.tg` | The system clipboard through IClipboard, whose signatures change with Android. |
| `app/platform/android/device/display.tg` | The screen: its size, and a mirror of it read as RGBA pixels. |
| `app/platform/android/device/input.tg` | Touch and key events injected through the input manager, so they look like the touchscreen and the keyboard. |
| `app/platform/android/device/installer.tg` | Installs a base APK and its splits through a PackageInstaller session, for ROMs where `pm install-create` is refused. |
| `app/platform/android/device/layout.tg` | The screen's accessibility tree through UiAutomation: dump, find, set text. |
| `app/platform/android/device/proxy.tg` | `proxy ...`: the router's self-service API, called from the phone because the router only answers the phone's own address. |
| `app/platform/android/device/settings.tg` | System settings the host asks for: clock and time zone, language, Wi-Fi. |
| `app/platform/android/video/cast.tg` | The video, audio and control server: its session loop. |
| `app/platform/android/video/cast_apps.tg` | Status bar panels, rotation and starting apps, through the system services. |
| `app/platform/android/video/cast_audio.tg` | The device's audio output, as raw PCM or Opus, read without blocking. |
| `app/platform/android/video/cast_control.tg` | Control messages: input injection, clipboard and dispatch. |
| `app/platform/android/video/cast_gate.tg` | The lock that lets only one PC drive a phone at a time. |
| `app/platform/android/video/cast_list.tg` | The one-shot listings: encoders, apps and app icons. |
| `app/platform/android/video/cast_log.tg` | `[server] LEVEL: message` on stdout or stderr, as the host expects. |
| `app/platform/android/video/cast_net.tg` | Sockets of the video server: non-blocking, so one loop serves all three. |
| `app/platform/android/video/cast_power.tg` | Whether the screen is on, and switching the panel off while streaming. |
| `app/platform/android/video/cast_video.tg` | The screen as an H.264 stream: encoder, mirrored display and framing. |
| `app/platform/linux/crypto.tg` | The system's libcrypto (BoringSSL on Android, OpenSSL on Linux): AES-GCM, the QUIC header-protection block, SHA-256 and HKDF. |
| `app/platform/linux/fd.tg` | Descriptors: errno, closing and blocking modes. |
| `app/platform/linux/files.tg` | Files, directories, the CPU architecture and random bytes. |
| `app/platform/linux/memory.tg` | Bytes and text in native memory, and a growable byte queue. |
| `app/platform/linux/process.tg` | Child processes in their own group, and the monotonic clock. |
| `app/platform/linux/run.tg` | Running a command to the end, with a deadline and a cap on what is kept. |
| `app/platform/linux/sockets.tg` | UDP, TCP and abstract-socket connections, and poll(). |
| `app/platform/linux/tls_link.tg` | A TLS 1.3 client connection (tigr_tls) over a non-blocking TCP socket. |
| `app/platform/linux/tls_platform_roots.tg` | Adapter tigr_tls asks for: the agent pins the gateway certificate, so it never reads a system trust store. |
| `app/platform/linux/tls_platform_sig.tg` | Ed25519 adapter tigr_tls asks for. |
| `app/platform/linux/x509_platform_sig.tg` | Ed25519 adapter tigr_tls asks for. |
| `app/server/agent/agent.tg` | Start-up and the reconnect loop. |
| `app/server/agent/calls.tg` | Calls that take a while, stepped from the session loop: `shell` and `auto` (a request to the automation daemon). |
| `app/server/agent/control_session.tg` | The control-only session over TLS/TCP: Hello, heartbeats, ping and RPC. |
| `app/server/agent/device.tg` | What the agent says about its phone, and the APK it runs from. |
| `app/server/agent/file_rpc.tg` | The `ls`, `rm` and `mkdir` methods. |
| `app/server/agent/rpc.tg` | Dispatching the gateway's RPC requests and collecting their results. |
| `app/server/agent/settings.tg` | The agent's command line: `--gateway host:port [--id ID] [--token T] [--jar pkg:NAME/path] [--pin HEX] [--state DIR]`. |
| `app/server/agent/trust.tg` | The gateway's certificate fingerprint and this phone's own key, kept in a directory the file API never touches. |
| `tools/dexgen/dex.tg` | A small DEX writer: classes whose methods are native, plus the few method bodies Android needs in bytecode (a constructor that calls super, and a static initializer that loads the library). |
| `tools/dexgen/dex_bytes.tg` | Byte output and the two checksums of a DEX header. |
| `tools/dexgen/dex_model.tg` | The classes to write: names, access flags and which body each method gets. |
| `tools/dexgen/dex_pool.tg` | The sorted string, type, prototype, field and method tables. |
| `tools/dexgen/gen.tg` | Writes classes.dex: the Java classes the APK needs, all native. |

External modules: `tigr_android` (imported as `android.*`), copied into the build stage by
`tools/build.ps1`; the TLS stack of the agent, pinned in `tools/modules.lock` and fetched into
`modules/` by `tools/fetch_modules.ps1`, which also applies `tools/patches`.
