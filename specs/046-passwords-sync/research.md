# Research: how to write to Passwords from a command

**Date**: 2026-12-10, macOS 27.2.1, Swift 6.4.2, Google Chrome 158.

Probes are small programs outside the repository. Each probe used a fictional item in the reserved
domains `example.invalid` or `example.com` and a fictional password.

## R1. Security framework, `SecItemAdd`

`kSecClassInternetPassword` with `kSecAttrSynchronizable = true` and
`kSecUseDataProtectionKeychain = true`, three access groups: none, `com.apple.cfnetwork`,
`com.apple.password-manager`.

| Signature | Result for each group |
|---|---|
| ad hoc | `-34018` (errSecMissingEntitlement) |
| Apple Development certificate, no profile | `-34018` |

The entitlements of Passwords.app list its keychain groups: `com.apple.cfnetwork`,
`com.apple.password-manager` and others with the prefix `com.apple.`. An app outside Apple cannot
get these groups. An app with a profile writes to its own group, and Passwords shows only its
own groups. A profile is also a forbidden requirement (constitution III). Rejected.

## R2. `security add-internet-password`

The command writes to the file keychain (the login keychain). Passwords reads the data protection
keychain. A probe item was added to the login keychain and then removed. The check in the window of
Passwords did not finish: a search through accessibility does not filter the list (R6). Rejected for
the architectural reason above.

## R3. AuthenticationServices

- `ASCredentialDataManager.save(password:for:title:anchor:)` (26.2) has
  `@available(macOS, unavailable)` in the SDK.
- `SecAddSharedWebCredential` is deprecated in 26.2. It needs the associated domains entitlement
  and a file on the web site. It does not work for any site.
- `ASCredentialExportManager.requestExport()` (Credential Exchange, 26.0) from a signed AppKit
  probe: `NSCocoaErrorDomain 4099`. An exporter must be a credential provider with an entitlement.

Rejected.

## R4. Import of a CSV file

Passwords.app has these interfaces only: the URL scheme `otpauth` and the Shortcuts action "Search
in Passwords". It has no document types, AppleScript dictionary or App Intents for passwords. An import is
possible only through the menu and an open panel. That is GUI automation, and the password stays in
a file for that time. Rejected.

## R5. The native messaging helper of the browser extension

`/System/Cryptexes/App/System/Library/CoreServices/PasswordManagerBrowserExtensionHelper.app`
is the native host `com.apple.passwordmanager` of the iCloud Passwords extension. It has the
keychain groups of Passwords. Its protocol has the commands `GetLoginNames4URL` (4),
`GetPassword4LoginName` (5), `SetPassword4LoginName_URL` (6), `Hello` (14).

- A start from a shell: SIGKILL, exit code 137. The signature has a parent launch constraint. The
  parent has the entitlement `com.apple.developer.web-browser.public-key-credential`. Or it is one
  of about 35 browsers, by signing identifier and team ID. Examples: Google Chrome `EQHXZ8M8AV`,
  Microsoft Edge, Brave, Vivaldi, ungoogled-chromium, Helium, Firefox. A browser that we build and
  sign does not match. A browser that the user installed matches.
- `bendews/apw` (open source) uses this path. It needs Deno, a daemon with a headless Chromium and
  the extension installed from the Chrome Web Store. On macOS 27.2 `apw start` fails (its issue
  #79). A paired daemon gives every process of the user all passwords without Touch ID. Rejected as
  a dependency. The path itself is accepted.
- The browser allows the native host only for the origin of the extension
  `pejdijmoenmkgeppbflobdenhhabjlaj`. The ID comes from the public key of the extension (CRX3
  header). An unpacked extension with this public key in `manifest.json` gets the same ID.
- Probe: Chrome 158, `--headless=new`, a temporary `--user-data-dir`,
  `--remote-debugging-pipe`, `--enable-unsafe-extension-debugging`, then the DevTools command
  `Extensions.loadUnpacked`. The extension calls `chrome.runtime.connectNative`. `Hello` gives the
  capabilities: macOS 27.2, `shouldUseBase64`, `canSaveAccountWithEmptyUserName`. No TCP port.

### Pairing and messages

- SRP-6a, group of 3072 bits from RFC 5054, g = 5, SHA-256. The client sends `MSG 0` with
  `TID` (16 random bytes), `A` and `PROTO: [1]`. macOS shows a code of 6 digits. The password of SRP
  is the code. The identity is the base64 of `TID`.
- x = H(salt, H(identity ":" code)), k = H(N, pad(g)), u = H(pad(A), pad(B)),
  K = H(S). The key of the session is the first 16 bytes of K.
- `PROTO 1`: M = H(H(N) xor H(pad(g)), H(identity), salt, A, B, K), the server proof
  HAMK = H(A, M, K).
- A message: `{TID, SDATA}`. SDATA is AES-128-GCM with a 16-byte IV and a 128-bit tag: the client
  sends `ciphertext || tag || IV`, the helper sends `IV || ciphertext || tag`.
- The session lives in the helper process. The extension of Apple does not store it. A new browser
  start needs a new code.
- The probe client in JavaScript (BigInt, WebCrypto) paired on the first try. The server proof was
  correct.

### Write, read, delete

| Request | Result |
|---|---|
| cmd 6, `ACT 4` (maybe add), `NURL` = host in `example.com` | `STATUS 0`, the item is in Passwords, iCloud |
| the same again with another password | `STATUS 0`, the password of the item changed |
| cmd 6 with `NURL` in `example.invalid` (host or URL) | `STATUS 0`, nothing stored |
| cmd 6, `ACT 3` (add new) or cmd 7 | `STATUS 0`, same as `ACT 4` |
| cmd 6 with `customTitle` or `TITLE` in the body | ignored, the title is "Example" from the site |
| cmd 4, `ACT 5`, `URL` = host | the entries: `USR`, `sites`, `customTitle`, `PWD: "Not Included"` |
| cmd 4 with a URL `https://host/` | `STATUS 3` (no results) |
| cmd 5, `ACT 2`, `URL` = host, `USR` | the entry with `PWD` |
| cmd 6, `ACT 0` (delete) | `STATUS 0`, the item stays |

The reply to cmd 6 comes as cmd 4 without `QID`. A new item can need some seconds before a search
finds it.

## R6. GUI automation of Passwords.app

Passwords locks itself after some minutes, then it needs Apple Watch or the password. A value set
through accessibility does not start the search filter. The accessibility tree shows the list of
all items. A click on an old element index can open "Delete password". Rejected: kept only as a
last resort, not used.

## Decision

Path R5 with our own client: a Swift helper starts an accepted browser that is installed, headless
and with a temporary profile. It loads our extension and drives it over the DevTools pipe. The
extension implements the pairing and the messages. The human types the code for each run.
