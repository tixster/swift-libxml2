# Development checks

Run these commands from the package directory. The SDK check requires Xcode.

```sh
swift test
swift test -c release
swift test --sanitize address
swift test --sanitize thread
Scripts/check-apple.sh
Scripts/docs.sh
swift run --package-path Benchmarks -c release XML2Benchmarks 10000 7
```

The DocC script generates `.build/XML2.doccarchive`, treats warnings as
errors and runs the example extracted from the [reading guide](Sources/XML2/XML2.docc/ReadingBooks.md).

The benchmark takes a row count and an odd sample count. It measures the
median elapsed time after one warm-up per operation. MiB/s uses the original
document size even for in-memory traversal. The DOM heap figure is a
process-wide change in live allocated bytes while the parsed tree is alive.
Allocator caching and other work can affect it. It does not measure total
allocation calls or peak memory.

### Reproducing randomized checks

```sh
XML2_SEED=42 XML2_CASES=1 swift test --filter randomizedRoundTrips
XML2_SEED=1 XML2_CASES=100000 swift test -c release --filter randomizedRoundTrips
```

Each seed generates a small tree with mixed Unicode text, CDATA and comments.
The test compares DOM round trips with pull and push events, varies byte
boundaries and verifies rejection of truncated XML. The default is 64 cases.
The workflow increases this to 1,000 per Release job and 100,000 on weekly
runs on macOS and Ubuntu. This is deterministic property testing, with no
coverage-guided fuzzing engine.

See the [roadmap](ROADMAP.md) for milestones and coverage checks.
## Windows x64

Use the Swift 6.4 Windows toolchain, Visual Studio C++ build tools, a Windows
SDK and [vcpkg](https://github.com/microsoft/vcpkg). From an x64 Developer
PowerShell in this checkout, set the path to your bootstrapped vcpkg installation.

```powershell
$env:VCPKG_ROOT = "C:\src\vcpkg"
. .\Scripts\windows.ps1 -Install
swift test @XmlSwiftPMArgs
swift test -c release @XmlSwiftPMArgs
```

The script installs the dynamic `libxml2:x64-windows` triplet and prepends
its include, library and DLL paths to the current process environment.
Omit `-Install` on later runs. Pass `@XmlSwiftPMArgs` to SwiftPM commands
such as `swift build @XmlSwiftPMArgs` so the Clang importer and linker
receive the search paths explicitly. Deploy the vcpkg
runtime DLLs with the app or keep the vcpkg bin directory on PATH.

The Windows manifest uses a C target linked with `libxml2.lib` and
`ntdll.lib`. It does not require MSYS2 or SwiftPM unsafe flags. The scoped
directory resolver accepts local drive paths. It opens each child relative
to the parent handle and rejects reparse points and alternate streams.
Windows support is experimental pending native CI verification.

Check `XMLFeature.schematron.isAvailable` before using Schematron. Builds of
libxml2 without this module can still use DTD, XSD and Relax NG.

