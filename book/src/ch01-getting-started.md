# 1. Getting Started

Let's install XCaml, create your first project, and compile it to a standalone native executable.

## Installing with `xcamlup`

XCaml ships with `xcamlup`, a toolchain manager modeled on `rustup`:

```bash
curl -fsSL https://raw.githubusercontent.com/zksecurity/xcaml/main/scripts/install.sh | sh
export PATH="$HOME/.xcaml/bin:$PATH"
xcamlup show
```

If you are building from a local checkout of `zksecurity/xcaml`:

```bash
./configure --prefix="$(pwd)/_install"
make -j"$(nproc)" && make install
make -C xcaml
./_install/bin/xcamlup toolchain link dev ./_install
```

You can pin a project to a specific toolchain by adding an `xcaml-toolchain.toml` file at the project root:

```toml
channel = "dev"
```

## Hello, XCaml!

Create a new binary project using `xcaml new`:

```bash
xcaml new hello_xcaml
cd hello_xcaml
```

XCaml generates a standard Cargo-style layout:

```text
hello_xcaml/
├── xcaml.toml
├── .gitignore
└── src/
    └── main.xc
```

Open `src/main.xc`:

```rust
fn greet(name: String) -> String {
    "Hello, " ++ name ++ "!"
}

fn main() {
    println(greet("XCaml"));
}

#[test]
fn test_greet() {
    assert_eq(greet("world"), "Hello, world!");
}
```

Compile and execute it natively:

```bash
xcaml run          # compiles target/debug/hello_xcaml and runs it
xcaml test         # discovers and executes all #[test] functions
xcaml build --release   # optimized native binary in target/release/hello_xcaml
```

Notice there is no Dune file, no opam switch setup, and no separate build configuration. `xcaml` compiles `.xc` source directly through the OCaml 5.5.2 native backend in-process.
