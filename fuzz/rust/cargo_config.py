"""cargo_config.py DIR: the keys of the project's cargo configuration that would put another program or library in the place
of the pinned toolchain's or the harness's, and that no variable of the build can override (control c177 (v) to (y)).

It reads what cargo reads for a build in DIR: .cargo/config and .cargo/config.toml there and in each directory above it.
run_fuzz.sh calls it in the build's jail, so a file that cargo cannot see is not judged. Cargo's own home is the pinned
tree's and is not read here. One line per finding, "FILE: KEY: why". Exit 0: none; 1: findings; 2: a file cannot be read.

Not judged, because run_fuzz.sh sets the variable that cargo puts before the key, for both builds: build.rustc,
build.rustc-wrapper, build.rustc-workspace-wrapper, build.rustflags, target.*.rustflags and target.*.linker; and a
rust-toolchain file."""
import os
import re
import sys
import tomllib

# What a program of the build finds its helpers and libraries by, and the harness's own variables (fuzz/run_fuzz.sh). Not
# RUSTC, RUSTC_WRAPPER and RUSTC_WORKSPACE_WRAPPER: cargo reads its own environment for them, not this table, and RUSTC is
# there the toolchain's own binary, not rustup's proxy, so nothing below cargo asks rustup. RUSTUP_TOOLCHAIN cargo refuses here itself.
ENV = re.compile(r"PATH|LD_.*|LIBRARY_PATH|GCC_EXEC_PREFIX|COMPILER_PATH|FV_.*")


def findings(conf):
    if "include" in conf:
        yield "include", "a file that it names is not read here; write its keys into this file"
    if isinstance(conf.get("alias"), dict) and "fuzz" in conf["alias"]:
        yield "alias.fuzz", "cargo would run it in place of cargo-fuzz"
    for name in conf["env"] if isinstance(conf.get("env"), dict) else ():
        if ENV.fullmatch(name):
            yield f"env.{name}", "it decides which programs, libraries or oracle the build uses"


def main():
    d, bad = os.path.abspath(sys.argv[1]), 0
    while True:
        for name in ("config", "config.toml"):
            path = os.path.join(d, ".cargo", name)
            try:
                with open(path, "rb") as f:
                    conf = tomllib.load(f)
            except (FileNotFoundError, NotADirectoryError):
                continue
            except (OSError, ValueError) as e:
                print(f"{path}: cannot be read: {e}")
                return 2
            for key, why in findings(conf):
                print(f"{path}: {key}: {why}")
                bad = 1
        if os.path.dirname(d) == d:
            return bad
        d = os.path.dirname(d)


if __name__ == "__main__":
    sys.exit(main())
