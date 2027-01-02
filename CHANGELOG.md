# Changelog

## [1.14.0](https://github.com/secretbar/secretbar/compare/v1.13.1...v1.14.0) (2027-01-01)


### Features

* use the open Safari tab through Apple Events ([2cf5617](https://github.com/secretbar/secretbar/commit/2cf56170fb4df9cdc207d04471680517faf8a61e))
* use the open Safari tab through Apple Events ([4c20256](https://github.com/secretbar/secretbar/commit/4c20256f9ca514c1a5feebff57d2ab3b9bfe393a))


### Bug Fixes

* **app:** do not overwrite a secret, show the real access state ([5ca96f8](https://github.com/secretbar/secretbar/commit/5ca96f8a33c49a75ade597d0f744a8dfa4e48631))
* **app:** do not overwrite a secret, show the real access state ([38c1982](https://github.com/secretbar/secretbar/commit/38c19820ec3fe40271fa612a9ca77a001b68eee3))
* do not lose, change or show values by mistake ([f981a7d](https://github.com/secretbar/secretbar/commit/f981a7d9d8ca7f1876c3ad11bcbeda6b0d8871a8))
* do not lose, change or show values by mistake ([145e4bc](https://github.com/secretbar/secretbar/commit/145e4bcfcc5d4b6d787847a936bd5da3711799bd))
* keep the store and its agent safe in bad conditions ([5970cca](https://github.com/secretbar/secretbar/commit/5970cca43400b645c0191a736d21893960b971c0))
* keep the store and its agent safe in bad conditions ([9fb538c](https://github.com/secretbar/secretbar/commit/9fb538c7e771c092d7214c3465d117a1ba14a96d))
* make the hook, installer, extension and bridge fail safely ([bfdfe83](https://github.com/secretbar/secretbar/commit/bfdfe833ceb9beca0ca39b5c4cda9f65c1e278e7))
* make the hook, installer, extension and bridge fail safely ([8a21138](https://github.com/secretbar/secretbar/commit/8a211389d48baa3a97bb8f797ac21468451611e1))

## [1.13.1](https://github.com/secretbar/secretbar/compare/v1.13.0...v1.13.1) (2026-12-16)


### Bug Fixes

* **app:** find the secret command through the first link only ([5acd0f9](https://github.com/secretbar/secretbar/commit/5acd0f98005112742994e99c7f28736c550f6e4e))

## [1.13.0](https://github.com/secretbar/secretbar/compare/v1.12.0...v1.13.0) (2026-12-15)


### Features

* **cookie:** load a cookie jar into the orca browser ([58b8d51](https://github.com/secretbar/secretbar/commit/58b8d513105e7b66b14d1f7f90a9a1debc8edd27))

## [1.12.0](https://github.com/secretbar/secretbar/compare/v1.11.0...v1.12.0) (2026-12-10)


### Features

* **passwords:** add secret passwords push, status and pull ([43d4473](https://github.com/secretbar/secretbar/commit/43d4473e07868f180efd06fab4de510664b7e46c))
* **passwords:** sync secrets with the Passwords app ([0ce57f7](https://github.com/secretbar/secretbar/commit/0ce57f79dbaafda2cebe733df528ec7418d3d3ca))


### Bug Fixes

* avoid grep -q at the end of a pipe under pipefail ([e38ebf2](https://github.com/secretbar/secretbar/commit/e38ebf25fdfee23c3061aa361f11253fcca4acfc))
* **passwords:** send the url with each item message ([e67ebe1](https://github.com/secretbar/secretbar/commit/e67ebe11fd2c5de06094a694f30cd605378116b5))

## [1.11.0](https://github.com/secretbar/secretbar/compare/v1.10.0...v1.11.0) (2026-12-02)


### Features

* **app:** add notification actions for yolo, leases and expiry ([df0cbeb](https://github.com/secretbar/secretbar/commit/df0cbeb768e35c7c513a16192c283ad9c40d92e4))
* **app:** use system controls, a settings window and menu commands ([c598174](https://github.com/secretbar/secretbar/commit/c598174b1ef6b05a0aec13dffda170c3c656dd6f))
* show command windows in secretbar and add secret open ([585638d](https://github.com/secretbar/secretbar/commit/585638d1236ad8a2ff89b47e657430c0974b9552))


### Bug Fixes

* **app:** give the intent dialogs an explicit type ([2d73be9](https://github.com/secretbar/secretbar/commit/2d73be9a9f57565452bca558bd2072aa07c85654))
* **app:** show a banner for every notification ([0f4ef76](https://github.com/secretbar/secretbar/commit/0f4ef76d2850649aae2e913acac693baf0b277d2))
* **install:** go on when the auth helper keeps the old build ([c7c42fc](https://github.com/secretbar/secretbar/commit/c7c42fca69175541098cf7139c8347e4b57df13d))

## [1.10.0](https://github.com/secretbar/secretbar/compare/v1.9.0...v1.10.0) (2026-11-20)


### Features

* add yolo mode for agents ([4d0b808](https://github.com/secretbar/secretbar/commit/4d0b808edf299028b7fd29e2e64e7610ab15eaf8))
* **app:** add a yolo switch to the menu ([315036c](https://github.com/secretbar/secretbar/commit/315036cd780f6cfd3d930478b00321a0af0859fe))

## [1.9.0](https://github.com/secretbar/secretbar/compare/v1.8.0...v1.9.0) (2026-11-14)


### Features

* **app:** add german, french, spanish, italian, portuguese and polish ([e0f00b3](https://github.com/secretbar/secretbar/commit/e0f00b3edf0efa9ab9de7b6b0abce1864557532a))

## [1.8.0](https://github.com/andrewkomkov/secret-cli/compare/v1.7.1...v1.8.0) (2026-11-14)


### Features

* **cookie:** translate the Safari extension into Russian ([55bf33e](https://github.com/andrewkomkov/secret-cli/commit/55bf33e42be7091f861b7f0708bb7d6c4b4ffa23))
* **ls:** find secrets by meaning with the on-device model ([b28025b](https://github.com/andrewkomkov/secret-cli/commit/b28025b9eed36c8ae1eeda67742058848e480b85))
* **secretbar:** search in SecretBar from Siri and Spotlight ([1692da0](https://github.com/andrewkomkov/secret-cli/commit/1692da0bdd51a2fa8b6666209e82660971ce8d40))
* **store:** seal values with ML-KEM-768 and P-256 from the Secure Enclave ([c70504e](https://github.com/andrewkomkov/secret-cli/commit/c70504e1f8d8fe3cae489bc232560a43d8ac83ac))


### Bug Fixes

* **secretbar:** build the search intent only with the Xcode 26 SDK ([ae66f1b](https://github.com/andrewkomkov/secret-cli/commit/ae66f1bb589c1ec345d1084c003a2237780413e1))
* **store:** open each value again before touchid pq writes the store ([0527203](https://github.com/andrewkomkov/secret-cli/commit/052720346205200409dd6bfe0895969963965c70))

## [1.7.1](https://github.com/andrewkomkov/secret-cli/compare/v1.7.0...v1.7.1) (2026-11-06)


### Bug Fixes

* **lease:** print the lease end without .first ambiguity ([cf0204f](https://github.com/andrewkomkov/secret-cli/commit/cf0204ff1637e20a9055c4d8c3faff3edd617021))

## [1.7.0](https://github.com/andrewkomkov/secret-cli/compare/v1.6.1...v1.7.0) (2026-11-06)


### Features

* **cookie:** merge jars on import instead of overwriting ([ae36b81](https://github.com/andrewkomkov/secret-cli/commit/ae36b8129c7fe701ed58d2d2a92afa12f308cb5a))
* **lease:** hold leased secrets across screen lock ([6d5b6f3](https://github.com/andrewkomkov/secret-cli/commit/6d5b6f3f6e029e1fae95af3aa9c8d92aa5ddc316))
* **lease:** show the lease in SecretBar ([adf549f](https://github.com/andrewkomkov/secret-cli/commit/adf549fd21920f5b1922d26da680fa5ba3f53490))

## [1.6.1](https://github.com/andrewkomkov/secret-cli/compare/v1.6.0...v1.6.1) (2026-11-04)


### Bug Fixes

* **cookie:** extension icon and the cookie-jar run example ([278b169](https://github.com/andrewkomkov/secret-cli/commit/278b16935fed0cc8638c0880d63fcd8f499e3cdc))
* **cookie:** keep extension entitlements so Safari registers it ([ab324ff](https://github.com/andrewkomkov/secret-cli/commit/ab324ff02c8d8add0eb80a7f9d93311e02c41ba3))

## [1.6.0](https://github.com/andrewkomkov/secret-cli/compare/v1.5.0...v1.6.0) (2026-11-04)


### Features

* **cookie:** add loopback bridge daemon and Safari extension assets ([15a1a54](https://github.com/andrewkomkov/secret-cli/commit/15a1a545852f5e6362557dd4239a04d13fd7b840))
* **cookie:** build and install the Safari extension app ([d0a1e6f](https://github.com/andrewkomkov/secret-cli/commit/d0a1e6fa7c73cbeaaaefa12cc4edc011f8432d92))

## [1.5.0](https://github.com/andrewkomkov/secret-cli/compare/v1.4.0...v1.5.0) (2026-11-04)


### Features

* **cookie:** add cookie jars with import and run --cookie-jar ([00c0349](https://github.com/andrewkomkov/secret-cli/commit/00c03497a67a6681ceaa00097d112bab56094d34))

## [1.4.0](https://github.com/andrewkomkov/secret-cli/compare/v1.3.0...v1.4.0) (2026-11-03)


### Features

* **cookie:** read cookies from all Safari profiles ([4ae0cb4](https://github.com/andrewkomkov/secret-cli/commit/4ae0cb48c122437913665d53c62c2af536fa24ef))

## [1.3.0](https://github.com/andrewkomkov/secret-cli/compare/v1.2.0...v1.3.0) (2026-11-03)


### Features

* **cookie:** import Safari cookies into the store ([7230a95](https://github.com/andrewkomkov/secret-cli/commit/7230a95e467a513192a12077ff7711c1a0deac5b))

## [1.2.0](https://github.com/andrewkomkov/secret-cli/compare/v1.1.0...v1.2.0) (2026-10-23)


### Features

* add secret version ([536c953](https://github.com/andrewkomkov/secret-cli/commit/536c9536d877b17a9b67955f17c0267ef95764b6))
* **app:** english interface with a russian translation ([966b2e7](https://github.com/andrewkomkov/secret-cli/commit/966b2e73d5cd921a19e9a56f66005a5131fbfd2e))
* **app:** return copies the reference, shift-return the value, add a secret from the menu bar panel ([521b94e](https://github.com/andrewkomkov/secret-cli/commit/521b94ea1a76b0ad585692dd9663bd0c74e0312e))
* **site:** landing page with motion design ([3864e4d](https://github.com/andrewkomkov/secret-cli/commit/3864e4d99a1fad1c7fef8f21016bd6af0834bebb))


### Bug Fixes

* **app:** give the intent dialog an explicit type for older swift ([b038708](https://github.com/andrewkomkov/secret-cli/commit/b038708e70fa68f1907b315b27bd57b8b42d8f19))
* keep install.sh going when launch services refuses to open secretbar ([4be4fb7](https://github.com/andrewkomkov/secret-cli/commit/4be4fb71d2da6d66804368207f436eb21ea7ccfe))
* **site:** raise the contrast of muted text, load fonts without blocking ([7af013d](https://github.com/andrewkomkov/secret-cli/commit/7af013d8e2c5b099d6789b3cfe7590db4e1f524a))
