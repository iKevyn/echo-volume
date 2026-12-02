# Echo Volume

<img src="docs/icon.png" width="128" alt="Echo Volume icon">

A menu bar app to control the volume of your Amazon Echo / Alexa speakers from the Mac.

## Highlights

- Volume slider and mute per Echo device and speaker group, plus a floating HUD.
- Global shortcuts: ⌥⌘↑ / ⌥⌘↓ to change volume, ⌥⌘M to mute.
- Now playing with play / pause / next / previous (falls back to the Spotify desktop app when it is playing on the Echo through Spotify Connect).
- Send text commands to Alexa ("turn off the lights").
- One click to connect the Mac to the Echo over Bluetooth and switch the Mac's audio output to it.

## How it works

The Swift menu bar app talks to a small local Node.js bridge (`server/`) bound to `127.0.0.1`. The bridge uses [alexa-remote2](https://github.com/Apollon77/alexa-remote) to call the same web API the Alexa app uses.

**No credentials are stored in this repository or in the app bundle.** On first launch the app opens a local login proxy (`http://127.0.0.1:37642`) where you sign in to Amazon yourself. The resulting session cookie is saved only on your machine at `~/Library/Application Support/EchoVolume/cookie.json` (file mode 600). Signing out in the app deletes it.

## Configuration

The Amazon marketplace defaults to `amazon.com.br` with `pt-BR`. To use another region, copy the example config:

```sh
mkdir -p ~/Library/Application\ Support/EchoVolume
cp server/config.example.json ~/Library/Application\ Support/EchoVolume/config.json
# then edit amazonPage (for example "amazon.com" or "amazon.de") and language
```

Environment variables `ECHO_AMAZON_PAGE`, `ECHO_LANGUAGE`, `ECHO_PORT` and `ECHO_PROXY_PORT` override the file. `config.json` and `cookie.json` are gitignored.

## Requirements

- macOS 14 or later
- Swift 5.10 toolchain (Xcode 16 or newer)
- Node.js 18+ (Homebrew `node` at `/opt/homebrew/bin` or `/usr/local/bin`)

## Build and run

```sh
./build.sh            # installs server deps if needed, builds build/Echo Volume.app
./build.sh --install  # also copies it to /Applications
```

Compile only:

```sh
cd server && npm ci
cd ../app && swift build -c release
```

`server/patch-proxy.js` runs on `npm install` and strips HSTS/CSP headers from the local login proxy so Safari does not force HTTPS on `127.0.0.1`.

`build.sh` signs with a local self-signed identity if present (default `Kevyn Dev`, override with `SIGN_IDENTITY`), otherwise ad-hoc.

The UI is in Brazilian Portuguese.

## Disclaimer

Not affiliated with or endorsed by Amazon. Alexa and Echo are trademarks of Amazon.com, Inc. This app relies on an unofficial API that may change at any time.

## License

MIT, see [LICENSE](LICENSE).
