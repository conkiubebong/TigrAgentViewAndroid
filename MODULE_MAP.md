# Module map

`main.tg` is the only entry point of the APK library. `app/core` has no
Android calls; everything under `app/platform` does.

| File | What it does |
| --- | --- |
| `main.tg` | Entry of libapp.so: binds the native methods of the generated classes. |
| `app/core/agent/base64.tg` | Standard base64 with padding, for command output in RPC replies. |
| `app/core/agent/file_policy.tg` | Which paths the gateway may touch: shared storage and /data/local/tmp, without `..`, and never the agent's own pin and key. |
| `app/core/auto/command.tg` | Parsing request lines and writing replies. |
| `app/core/auto/gesture.tg` | The path of a human-looking swipe (30 % / 40 % / 30 %). |
| `app/core/auto/json_bytes.tg` | JSON written straight into C memory as UTF-8, for the layout dump. |
| `app/core/auto/json.tg` | The little JSON the daemon needs: parsing selectors, writing replies. |
| `app/core/auto/pieces.tg` | A long str in short pieces: DaoMai 0.2.53 takes quadratic time to step through or encode a long non-ASCII str. |
| `app/core/auto/selector.tg` | uiautomator2-style selectors and the -layout field filter. They must mean the same as the host's matching: an unknown keyword fails the whole selector, because ignoring it would widen it and tap something else. |
| `app/core/help/commands.tg` | The adb commands the app's screen lists: (title, description, command). |
| `app/core/install/splits.tg` | Which APKs of a bundle (.xapk, .apkm, .apks) belong to this phone. A bundle carries splits for every configuration: of each ABI and screen density set only one may be installed; base, feature and language splits all stay. |
| `app/core/protocol/gateway.tg` | Agent <-> gateway messages: the envelope, the control-stream framing and the header in front of every access unit. |
| `app/core/protocol/wire.tg` | The part of protobuf the gateway protocol uses: varints and length-delimited fields. Zero values are left out, as prost does. |
| `app/core/quic/params.tg` | Variable-length integers and the transport parameters (RFC 9000 16, 18). |
| `app/core/quic/ranges.tg` | A set of integers kept as sorted, disjoint half-open ranges: received packet numbers, and the stream bytes that were acknowledged or must be sent again. |
| `app/core/quic/recovery.tg` | Round-trip estimate and congestion window (RFC 9002), times in microseconds. |
| `app/core/video/scr_options.tg` | `key=value` options of the video server (version 4.1-daomai). |
| `app/core/video/scr_pointers.tg` | Turns single touch messages into Android motion events: the pointer list, multi-touch actions and the mouse button sequence. |
| `app/core/video/scr_protocol.tg` | Control messages from the PC, all big-endian. |
| `app/core/video/scr_size.tg` | The encoded video size: the display's aspect ratio first, on the encoder's alignment, no larger than asked. |
| `app/core/vision/find.tg` | findimage and findcolor over raw RGBA pixels (no Android types). The score is the zero-mean normalised cross-correlation at full resolution (OpenCV's TM_CCOEFF_NORMED). Candidates come from a search over box-shrunk copies, so a screen is scanned without a full-resolution pass everywhere. |
| `app/platform/android/base/platform_jni.tg` | The process-wide JNI handle and the few JNI calls android.jni does not cover. |
| `app/platform/android/base/shell.tg` | Running a shell command and reading what it prints. |
| `app/platform/android/base/shell_context.tg` | A Context whose package matches the shell uid this process runs as. |
| `app/platform/android/base/unix_socket.tg` | Abstract-namespace Unix sockets (bionic). |
| `app/platform/android/components/components.tg` | The installed app's components: torch, numbered wallpaper, keyboard. |
| `app/platform/android/components/install_job.tg` | Installing what the user picked: an APK, or a bundle of splits. The app has one thread, so the work is cut into slices posted to the main looper. |
| `app/platform/android/components/main_screen.tg` | What the app shows when opened: a button that installs an APK or a bundle, and every adb command the APK understands, each with a Copy button. |
| `app/platform/android/components/widgets.tg` | The few Android views the app's screen is built from, made in code. |
| `app/platform/android/daemon/cli.tg` | The one-shot verbs of `app_process ... com.daomai.agent.Main`. |
| `app/platform/android/daemon/commands.tg` | What each request line of the daemon does. |
| `app/platform/android/daemon/server.tg` | The `daomai` daemon: one client, one request line, one reply line. |
| `app/platform/android/device/bitmap.tg` | android.graphics.Bitmap: decoding templates, reading pixels, writing PNG. |
| `app/platform/android/device/clipboard.tg` | The system clipboard through IClipboard, whose signatures change with Android. |
| `app/platform/android/device/display.tg` | The screen: its size, and a mirror of it read as RGBA pixels. The mirror (a virtual display feeding an ImageReader) is kept between requests, so a second look at the screen costs no capture. `release` drops it. |
| `app/platform/android/device/input.tg` | Touch and key events injected through the input manager, so they look like the touchscreen and the keyboard. |
| `app/platform/android/device/installer.tg` | Installs a base APK and its splits through a PackageInstaller session, for ROMs where `pm install-create` is refused. |
| `app/platform/android/device/layout_fast.tg` | The unfiltered layout dump without a str per node; same bytes as layout.tg's. |
| `app/platform/android/device/layout.tg` | The screen's accessibility tree through UiAutomation: dump, find, set text. The connection is made on first use and kept; Android allows only one. |
| `app/platform/android/device/proxy.tg` | `proxy ...`: the router's self-service API, called from the phone because the router only answers the phone's own address. |
| `app/platform/android/device/settings.tg` | System settings the host asks for: clock and time zone, language, Wi-Fi. |
| `app/platform/android/video/cast.tg` | `app_process ... com.genymobile.scrcpy.Server 4.1-daomai`: screen, sound and control over up to three sockets, all served by one loop. DaoMai's native backend has no threads, so nothing here may block: sockets are written without waiting and the encoder is polled with a short timeout. |
| `app/platform/android/video/cast_apps.tg` | Status bar panels, rotation and starting apps, through the system services. |
| `app/platform/android/video/cast_audio.tg` | The device's audio output, as raw PCM or Opus, read without blocking. |
| `app/platform/android/video/cast_control.tg` | Control messages: input injection, clipboard and dispatch. |
| `app/platform/android/video/cast_gate.tg` | The lock that lets only one PC drive a phone at a time. |
| `app/platform/android/video/cast_list.tg` | The one-shot listings: encoders, apps and app icons. |
| `app/platform/android/video/cast_log.tg` | `[server] LEVEL: message` on stdout or stderr, as the host expects. |
| `app/platform/android/video/cast_net.tg` | Sockets of the video server: non-blocking, so one loop serves all three. |
| `app/platform/android/video/cast_power.tg` | Whether the screen is on, and switching the panel off while streaming. |
| `app/platform/android/video/cast_repeat.tg` | Large video redrawn through GL: each new frame once plus three repeats 100 ms apart, then nothing, so a nearly still screen costs little. |
| `app/platform/android/video/cast_video.tg` | The screen as an H.264 stream: encoder, mirrored display and framing. |
| `app/platform/linux/crypto.tg` | The system's libcrypto (BoringSSL on Android, OpenSSL on Linux): AES-GCM, the QUIC header-protection block, SHA-256 and HKDF. It uses the CPU's crypto instructions, which video at several Mbit/s needs. |
| `app/platform/linux/cword.tg` | The C machine word: 32 bits on ARMv7, 64 on ARM64 and x86_64. Addresses and C ints cross into C through it. |
| `app/platform/linux/fd.tg` | Descriptors: errno, closing and blocking modes. |
| `app/platform/linux/files.tg` | Files, directories, the CPU architecture and random bytes. |
| `app/platform/linux/memory.tg` | Bytes and text in native memory, and a growable byte queue. |
| `app/platform/linux/process.tg` | Child processes in their own group, and the monotonic clock. |
| `app/platform/linux/quic/connection.tg` | A QUIC v1 client connection (RFC 9000, 9001, 9002) over a connected UDP socket, driven by the caller's poll loop. The server is known by the SHA-256 of its certificate. |
| `app/platform/linux/quic/keys.tg` | Packet protection (RFC 9001): keys from a TLS secret, and the key update. |
| `app/platform/linux/quic/packet.tg` | Packet headers and protection. Packet numbers are always four bytes long on the way out. |
| `app/platform/linux/quic/receive.tg` | Taking a datagram apart and acting on its frames (RFC 9000 12, 19). |
| `app/platform/linux/quic/space.tg` | One packet number space: what arrived (to acknowledge), what is in flight and the CRYPTO stream of its level. |
| `app/platform/linux/quic/state.tg` | The data of one client connection, shared by the receive and transmit sides. |
| `app/platform/linux/quic/streams.tg` | Stream state: bytes waiting to be sent or acknowledged, and reassembly of what arrives. |
| `app/platform/linux/quic/transmit.tg` | Building packets: acknowledgements, handshake bytes, control frames, datagrams and stream data, within the congestion window. |
| `app/platform/linux/quic/wire.tg` | Reading a decrypted packet and writing frames into a byte queue. |
| `app/platform/linux/run.tg` | Running a command to the end, with a deadline and a cap on what is kept. |
| `app/platform/linux/sockets.tg` | UDP, TCP and abstract-socket connections, and poll(). |
| `app/platform/linux/tls_link.tg` | A TLS 1.3 client connection (tigr_tls) over a non-blocking TCP socket. The gateway is known by the SHA-256 of its certificate. |
| `app/platform/linux/tls_platform_roots.tg` | Adapter tigr_tls asks for: the agent pins the gateway certificate, so it never reads a system trust store. |
| `app/platform/linux/tls_platform_sig.tg` | Ed25519 adapter tigr_tls asks for. The gateway's certificate is ECDSA P-256, so Ed25519 is refused rather than implemented. |
| `app/platform/linux/x509_platform_sig.tg` | Ed25519 adapter tigr_tls asks for. The gateway's certificate is ECDSA P-256, so Ed25519 is refused rather than implemented. |
| `app/server/agent/agent.tg` | Start-up and the reconnect loop. |
| `app/server/agent/audio.tg` | The phone's sound while somebody listens: an audio-only server, one Opus packet per QUIC datagram. |
| `app/server/agent/calls.tg` | Calls that take a while, stepped from the session loop: `shell` and `auto` (a request to the automation daemon). |
| `app/server/agent/control_queue.tg` | The control socket of a video server: input and settings out, clipboard messages back. |
| `app/server/agent/control_session.tg` | The control-only session over TLS/TCP: Hello, heartbeats, ping and RPC. No video is sent on it. |
| `app/server/agent/device.tg` | What the agent says about its phone, and the APK it runs from. |
| `app/server/agent/file_rpc.tg` | The `ls`, `rm` and `mkdir` methods. No symbolic link below an allowed root: one could lead outside it. |
| `app/server/agent/file_streams.tg` | Streams the gateway opens: a command whose output is streamed, a file upload and a file download. Each starts with a FileOp envelope. |
| `app/server/agent/main.tg` | Entry of the gateway agent, packaged as lib/<abi>/libdaomai_agent.so. |
| `app/server/agent/quic_session.tg` | The full session over QUIC: control messages on stream 0, video on one stream per access unit, sound in datagrams. |
| `app/server/agent/rpc.tg` | Dispatching the gateway's RPC requests and collecting their results. |
| `app/server/agent/scrcpy.tg` | One run of the video server from the APK: it connects back to an abstract socket the agent listens on, once per stream asked for. |
| `app/server/agent/screen.tg` | `wm size` / `wm density` chosen in the web. Kept on the phone, so a restart comes up the same; `on` false leaves the screen as it is. |
| `app/server/agent/settings.tg` | The agent's command line: `--gateway host:port [--id ID] [--token T] [--jar pkg:NAME\|path] [--pin HEX] [--state DIR]`. |
| `app/server/agent/trust.tg` | The gateway's certificate fingerprint and this phone's own key, kept in a directory the file API never touches. |
| `app/server/agent/video.tg` | Keeps one encoder running: starts the server, restarts it when it dies, applies tier changes, asks for keyframes and watches for a stuck stream. |
| `app/server/agent/video_feed.tg` | The video socket of a server: cuts it into access units and sends each on its own stream. When the uplink falls behind, everything up to the next keyframe is dropped so the decoder's reference chain stays whole. |
| `tools/dexgen/dex.tg` | A small DEX writer: classes whose methods are native, plus the few method bodies Android needs in bytecode (a constructor that calls super, and a static initializer that loads the library). Everything else lives in the .so. |
| `tools/dexgen/dex_bytes.tg` | Byte output and the two checksums of a DEX header. |
| `tools/dexgen/dex_model.tg` | The classes to write: names, access flags and which body each method gets. |
| `tools/dexgen/dex_pool.tg` | The sorted string, type, prototype, field and method tables. |
| `tools/dexgen/gen.tg` | Writes classes.dex: the Java classes the APK needs, all native. |

External modules are pinned in `tools/modules.lock` and fetched into `modules/` by
`tools/fetch_modules.ps1`, which also applies `tools/patches`: `tigr_android` (imported
as `android.*`) and the TLS stack of the agent.
