#!/usr/bin/env bash
# Fetch into a private staging directory. Never reuse partial reference builds.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -e tests/.ref ]]; then
  echo "tests/.ref already exists. Use a clean checkout to fetch again." >&2
  exit 1
fi
site=$(mktemp -d)
trap 'rm -rf "$site"' EXIT
mkdir "$site/out"
(
  cd "$site"
  fetch() { curl -fsSL --retry 3 --max-time 120 "$1" -o "$2"; }
  fetch https://raw.githubusercontent.com/evmts/guillotine/47e4c41cefc4c249247d7b17662e2a44979d107f/src/layer2/base/hardforks.zig out/hardforks.zig
  echo "dd8b6e7ed6948722eaa69f0ab078da395e85a17798c0abf6a3500d71cef94860  out/hardforks.zig" | sha256sum -c -
  fetch https://registry.npmjs.org/@tevm/effect/-/effect-2.0.1.tgz npm.tgz
  test "$(openssl dgst -sha512 -binary npm.tgz | openssl base64 -A)" = 'twR1vmYC9S+JdLejuNi0wokPJ2a6/iJ4KqMl8NbCPEdcis9cTHUSNHcfascSjlxp5a9xhRF3eApBzVRmrOPoqQ=='
  tar xzf npm.tgz package/dist/replay/op-stack.js

  rev=c757110600595f831e5c92c09d6a1925bc4051f8
  fetch "https://codeload.github.com/evmts/tevm-effect/tar.gz/$rev" source.tgz
  tar xzf source.tgz
  cd "tevm-effect-$rev"
  sha256sum -c - <<'SUM'
49feac3b16c43c98050f23739a983b943ea90a95a7b06971f61b655b2c141693  pnpm-lock.yaml
3da815a354f5ad27970bfd941b78a33f57dc578d9e8beb35072adcff0e7c84f9  src/replay/op-stack.vibe
8a7695c4c88aa0aa315cdc8f2fc8ba557d13053f1f979f673008e7ad4a80ad58  src/replay/wasm-call-abi.ts
SUM
  npm install --prefix "$site/runner" --ignore-scripts --no-audit --no-fund pnpm@11.25.0
  export PATH="$site/runner/node_modules/.bin:$PATH"
  pnpm install --frozen-lockfile --ignore-scripts --reporter=append-only
  pnpm run build
  cp dist/replay/{op-stack,wasm-call-abi}.js ../out/
  cp ../package/dist/replay/op-stack.js ../out/release.js
  printf '%s\n' '{"type":"module"}' >../out/package.json
  cd ../out
  sha256sum -c - <<'SUM'
c77f7f1614fc8df8a9ab4c8cbf62dbca7c584eb28c0a60b5235c6ea583616078  release.js
c964da57cae326dc9b320cfde53ddd323b9238c94ffd5945249722850c6436e1  op-stack.js
0bc4f02e045f954c789abfa120194328316cd017dbdae2c769e23a8a3588522b  wasm-call-abi.js
SUM
)
mv -T "$site/out" tests/.ref
