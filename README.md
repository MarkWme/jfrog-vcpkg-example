# JFrog vcpkg SBOM Demo

A minimal C++ project that demonstrates end-to-end JFrog platform integration
for C++ builds:

**vcpkg** (dependency management) → **Artifactory** (binary caching) → **SBOM**
(auto-generated at build time) → **Xray** (vulnerability scanning)

The application itself is intentionally trivial — a JSON pretty-printer that
also compresses its output with zlib. The point is to show the toolchain
working together, not the app.

## What it demonstrates

| Feature | Mechanism |
|---|---|
| C++ dependencies | `vcpkg.json` manifest declares `nlohmann-json`, `fmt`, `spdlog`, `zlib` |
| Artifactory binary cache | `VCPKG_BINARY_SOURCES` env var — vcpkg uploads compiled packages on first build, restores them on every subsequent build |
| Automatic SBOM | Post-build CMake step merges per-package `vcpkg.spdx.json` files into a single SPDX 2.3 document at `build/sbom.spdx.json` |
| Xray build scan | `jf bs` — checks the build against your configured Xray watches and policies |
| Xray SBOM scan | `jf scan build/sbom.spdx.json` — raw CVE scan of the SPDX document, independent of policies |

## Prerequisites

### Tools

**macOS**
```bash
brew install cmake ninja python3 vcpkg jfrog-cli

# Homebrew's vcpkg package is just the binary — it needs the ports tree separately
git clone --depth=1 https://github.com/microsoft/vcpkg.git ~/vcpkg
export VCPKG_ROOT=~/vcpkg
```

**Linux (Debian/Ubuntu)**
```bash
sudo apt-get install cmake ninja-build python3 git

# Install JFrog CLI
curl -fL https://install-cli.jfrog.io | sh

# Install vcpkg
git clone --depth=1 https://github.com/microsoft/vcpkg.git ~/vcpkg
~/vcpkg/bootstrap-vcpkg.sh -disableMetrics
export VCPKG_ROOT=~/vcpkg
```

You also need a C++17 compiler — `clang++` or `g++` — which is installed by
default on macOS (Xcode Command Line Tools) and most Linux distributions.

### JFrog Platform

You need a JFrog Platform instance with both **Artifactory** and **Xray** enabled.

Configure the JFrog CLI to point at it:
```bash
jf config add
# Prompts for:
#   Server ID: choose any short name, e.g. "my-instance"
#   JFrog Platform URL: https://myorg.jfrog.io
#   Access token: (generate one in the platform UI under User Profile → Access Tokens)

jf config use my-instance   # make it the default
jf rt ping                  # verify connectivity
```

### Artifactory repositories

Create two generic local repositories in Artifactory — you can use any names
you like, but you will pass the artifact repo name to `upload-sbom.sh` later.

Using the JFrog CLI:
```bash
jf rt curl -XPUT /api/repositories/vcpkg-cache-local \
  -H "Content-Type: application/json" \
  -d '{"rclass":"local","packageType":"generic","description":"vcpkg binary cache"}'

jf rt curl -XPUT /api/repositories/cpp-demo-local \
  -H "Content-Type: application/json" \
  -d '{"rclass":"local","packageType":"generic","description":"C++ demo artifacts"}'
```

Or create them in the Artifactory UI under **Administration → Repositories → Add Repository**.

## Build

### 1. Set environment variables

```bash
export VCPKG_ROOT=~/vcpkg          # path to your vcpkg clone

# Optional but recommended: Artifactory binary cache
# Replace <host>, <repo>, and <token> with your values.
export VCPKG_BINARY_SOURCES="clear;http,https://<host>/artifactory/<vcpkg-cache-repo>/{sha},readwrite,Authorization: Bearer <token>"
```

With `VCPKG_BINARY_SOURCES` set, the first build compiles each dependency and
uploads the result to Artifactory. Every subsequent build (locally or in CI)
pulls the pre-built binary from Artifactory instead of recompiling — cutting
build time from minutes to seconds once the cache is warm.

### 2. Configure (installs vcpkg dependencies)

```bash
cmake --preset default
```

> **macOS note:** if CMake cannot find Ninja, either run
> `export PATH="/opt/homebrew/bin:$PATH"` first, or create a local preset
> file (see [Local preset overrides](#local-preset-overrides) below).

### 3. Build (compiles app and generates SBOM)

```bash
cmake --build build
```

This produces:
- `build/jfrog-demo` — the compiled binary
- `build/sbom.spdx.json` — SPDX 2.3 SBOM listing all vcpkg dependencies

### 4. Run the app

```bash
./build/jfrog-demo                     # prints built-in dependency table
./build/jfrog-demo path/to/file.json   # pretty-prints any JSON file
```

## Upload, scan, and release

```bash
./scripts/upload-sbom.sh <artifact-repo> [build-number] [server-id] [signing-key]
```

| Argument | Required | Description |
|---|---|---|
| `artifact-repo` | Yes | Generic Artifactory repo to upload to (e.g. `cpp-demo-local`) |
| `build-number` | No | Defaults to `1.0.0` |
| `server-id` | No | JFrog CLI server ID — omit to use the configured default |
| `signing-key` | No | GPG key name in Artifactory — omit to use the platform default |

Example:
```bash
./scripts/upload-sbom.sh cpp-demo-local 1.0.0
```

The script runs five steps in sequence:

```
1. jf rt upload        → uploads jfrog-demo + sbom.spdx.json to Artifactory
2. jf rt build-publish → publishes build info (links artifacts to this build)
3. jf bs               → Xray build scan: checks against your watches and policies
4. jf scan             → Xray SBOM scan: shows every CVE found, policy or not
5. jf rbc              → creates a signed Release Bundle from the published build
```

**`jf bs` vs `jf scan` — what's the difference?**

`jf bs` (build scan) enforces your configured Xray *watches* and *policies*. It
reports *violations* — findings that breach a policy threshold. This is your
governance gate: it can fail a CI pipeline or block a release.

`jf scan` sends the SBOM file directly to Xray for indexing and returns every
CVE found in the declared components, regardless of whether any policy covers
it. Useful for raw visibility during development before policies are fully
configured.

**What does the Release Bundle add?**

A Release Bundle packages the binary and SBOM together as a single, signed,
immutable unit. The GPG signature gives you:

- **Integrity** — the contents cannot be altered without invalidating the signature
- **Traceability** — the bundle is tied to the exact build that produced it, including the build info and Xray scan results
- **Promotion** — the bundle can be promoted through environments (dev → staging → prod) using `jf rbp`, carrying its security posture with it
- **Distribution** — if you have edge nodes, `jf rbd` distributes the bundle to them

Prerequisites: a GPG signing key pair must be configured in Artifactory under
**Administration → Signing Keys**. Most instances have a `default-lifecycle-key`
already set up; if not, create one in the UI before running the script.

### Viewing results in the UI

After running `upload-sbom.sh`:
```
Build info:     https://<host>/ui/builds/jfrog-vcpkg-demo/
Xray results:   https://<host>/ui/scans-list/builds-scans/jfrog-vcpkg-demo/
Release Bundle: https://<host>/ui/release-lifecycle
```

## How the SBOM is generated

vcpkg writes a `vcpkg.spdx.json` file per installed package during
`cmake --preset default`. The post-build step in `cmake/sbom.cmake` collects
those files and merges them into a single project-level SBOM.

```
cmake --preset default
│
└─► vcpkg installs packages (manifest mode)
    └─► writes per-port SPDX 2.2 docs:
        build/vcpkg_installed/<triplet>/share/<port>/vcpkg.spdx.json

cmake --build build
│
└─► POST_BUILD step (cmake/sbom.cmake)
    └─► cmake_sbom_merge.py collects all vcpkg.spdx.json files
        └─► merges into build/sbom.spdx.json (SPDX 2.3)
```

The merge script rewrites all SPDX element IDs to avoid collisions across
packages and adds the application itself as the top-level package with
`DEPENDS_ON` relationships to each direct dependency.

## CI integration (GitHub Actions example)

```yaml
- name: Set up vcpkg
  run: |
    git clone --depth=1 https://github.com/microsoft/vcpkg.git ~/vcpkg
    echo "VCPKG_ROOT=$HOME/vcpkg" >> "$GITHUB_ENV"

- name: Configure Artifactory binary cache
  run: |
    echo "VCPKG_BINARY_SOURCES=clear;http,${{ vars.JF_URL }}/artifactory/vcpkg-cache-local/{sha},readwrite,Authorization: Bearer ${{ secrets.JF_ACCESS_TOKEN }}" >> "$GITHUB_ENV"

- name: Build
  run: |
    cmake --preset default
    cmake --build build

- name: Upload, scan, and create Release Bundle
  run: |
    jf config add ci --url "${{ vars.JF_URL }}" --access-token "${{ secrets.JF_ACCESS_TOKEN }}" --interactive=false
    ./scripts/upload-sbom.sh cpp-demo-local "${{ github.run_number }}" ci
```

## Local preset overrides

`CMakeUserPresets.json` (gitignored) can hold machine-specific settings so you
do not have to set environment variables before every build. Create it in the
project root:

```json
{
  "version": 3,
  "configurePresets": [
    {
      "name": "local",
      "inherits": "default",
      "environment": {
        "PATH": "/opt/homebrew/bin:$penv{PATH}",
        "VCPKG_ROOT": "/Users/yourname/vcpkg"
      }
    }
  ],
  "buildPresets": [{ "name": "local", "configurePreset": "local" }]
}
```

Then build with:
```bash
cmake --preset local
cmake --build build --preset local
```

## Project structure

```
.
├── CMakeLists.txt           # build definition + post-build SBOM generation
├── CMakePresets.json        # shared presets: default (Release/Ninja) and debug
├── vcpkg.json               # vcpkg manifest (declares dependencies)
├── vcpkg-configuration.json # pins the vcpkg registry baseline for reproducibility
├── src/
│   └── main.cpp             # demo application
├── cmake/
│   └── sbom.cmake           # generate_project_sbom() CMake function
└── scripts/
    ├── setup-env.sh         # source this to configure VCPKG_ROOT interactively
    ├── generate-sbom.sh     # re-run the SBOM merge without recompiling
    └── upload-sbom.sh       # upload → publish build info → jf bs → jf scan
```
