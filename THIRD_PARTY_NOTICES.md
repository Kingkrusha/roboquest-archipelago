# Third-party software

The code in this repository is under the MIT license (`LICENSE`). Roboquest itself and its content belong to
their owners and are not part of this project.

The mod zip (`RoboquestAP-<version>.zip`) also contains or is built from the following. Their license texts are
in the zip's `ue4ss/Mods/RoboquestAP/licenses/` folder.

| Component | Where | License |
|---|---|---|
| [RE-UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) | `dwmapi.dll`, `ue4ss/` (shipped as built) | MIT (`UE4SS-LICENSE.txt`) |
| [APCpp](https://github.com/N00byKing/APCpp) | linked statically into `main.dll` | LGPL-2.1 (`APCpp-LGPL-2.1.txt`) |
| [IXWebSocket](https://github.com/machinezone/IXWebSocket) | linked into `main.dll` (through APCpp) | BSD-3-Clause (`IXWebSocket-LICENSE.txt`) |
| [JsonCpp](https://github.com/open-source-parsers/jsoncpp) | linked into `main.dll` (through APCpp) | MIT / public domain (`JsonCpp-LICENSE.txt`) |
| [zlib](https://zlib.net) | linked into `main.dll` (through APCpp) | zlib (`zlib-LICENSE.txt`) |
| [Mbed TLS](https://github.com/Mbed-TLS/mbedtls) | linked into `main.dll` (through APCpp, Windows) | Apache-2.0 (`MbedTLS-LICENSE.txt`) |

## APCpp (LGPL-2.1)

`main.dll` links APCpp statically, at the commit pinned in `mod/cmake/Dependencies.cmake`, with the change in
`mod/cmake/apcpp-thread-safety.patch`. The complete source of the mod is in this repository, so you can rebuild
`main.dll` against a modified APCpp: change the pinned commit or the patch and follow "The mod DLL" in
`mod/README.md`. APCpp's own source is at https://github.com/N00byKing/APCpp.
