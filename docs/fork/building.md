# Building in Docker

There are two builds. The release build makes the same Linux package as the upstream releases. The
development build compiles the engine and the unit tests faster; the fork's branches are checked with it.

Run every container as your own user (`-u "$(id -u):$(id -g)"`), so that the build files in the mounted
source tree belong to you and not to root.

## Release build (Linux package)

The image is Debian 13 with pinned versions of OpenSceneGraph, SDL2, OpenAL, Bullet, MyGUI and FFmpeg
(`CI/brutal/linux.Containerfile`, `CI/brutal/build-deps.sh`).

```sh
docker build -t brutal-linux -f CI/brutal/linux.Containerfile CI/brutal
docker run --rm -u "$(id -u):$(id -g)" -v "$PWD:/src" -w /src brutal-linux \
    bash CI/brutal/build-linux.sh /src/build-linux /src/dist
```

The package is written to `dist/`. The Windows installer is built by `.github/workflows/windows.yml`.

## Development build with unit tests

This image mirrors the OpenMW GitLab CI Linux gcc job on Ubuntu 24.04. It uses the dependency script that
ships in the repository (`CI/install_debian_deps.sh`). Save this as `Dockerfile` in an empty folder next to a
copy of `CI/install_debian_deps.sh`:

```dockerfile
FROM ubuntu:24.04
COPY install_debian_deps.sh /tmp/install_debian_deps.sh
RUN bash /tmp/install_debian_deps.sh gcc openmw-deps openmw-deps-dynamic && rm -rf /var/lib/apt/lists/* apt-cache
ENV CCACHE_DIR=/ccache
```

Build the image, then configure and build the engine and the tests out of tree:

```sh
docker build -t bm-build:24.04 <folder>
docker run --rm -u "$(id -u):$(id -g)" -v "$PWD:/src" -v "$HOME/bm-build:/build" bm-build:24.04 \
    sh -c 'cmake -S /src -B /build -DCMAKE_BUILD_TYPE=Release \
               -DBUILD_OPENMW_TESTS=ON -DBUILD_COMPONENTS_TESTS=ON \
           && cmake --build /build -j4 --target openmw openmw-tests'
```

Run the unit tests:

```sh
docker run --rm -u "$(id -u):$(id -g)" -v "$HOME/bm-build:/build" bm-build:24.04 /build/openmw-tests
docker run --rm -u "$(id -u):$(id -g)" -v "$HOME/bm-build:/build" bm-build:24.04 \
    /build/openmw-tests --gtest_filter='MWMechanicsBrutalStaminaTest.*:CorpseThrow.*'
```

Results on 2026-11-30 (Ubuntu 24.04 container, GCC 13.3.0, `cmake --build /build -j4`):

| Branch | Tests |
|---|---|
| `feat/attack-fatigue-scaling` at `18ad852e5a` | 500 of 500 pass |
| `feat/throwable-corpses` at `5f94695792` | 501 of 501 pass |

The development binary links against the Ubuntu libraries in the image. Run it inside that image (for
example under `xvfb-run` for a headless test), not on the host.

## Lua host tests (no build needed)

The A-Life core, the emission rules and the A-Life interface view model are plain Lua modules. Their tests run with LuaJIT on the host,
from the repository root:

```sh
luajit scripts/data/alife_tests/run.lua      # 15 of 15 pass on main, 2026-11-30
luajit scripts/data/emission_tests/run.lua   # 21 of 21 pass on main, 2026-11-30
luajit scripts/data/alife_ui_tests/run.lua   # 14 of 14 pass on main, 2026-11-30
```

Each runner prints one `PASS` or `FAIL` line per test and exits with code 0 when every test passes.

## Other builds

Any other build follows the
[OpenMW build instructions](https://wiki.openmw.org/index.php?title=Development_Environment_Setup).
The Dark Messiah importer also needs its Python runtime:

```sh
python3 tools/dm-import/package_python.py <dir>
cmake -DBRUTAL_PYTHON_RUNTIME=<dir> ...
```
