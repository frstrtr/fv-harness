"""cargo_config.py DIR: the keys of the project's cargo configuration that would put another program or library in the place
of the pinned toolchain's or the harness's, and that no variable of the build can override (control c177 (v) to (y), (z),
(za)).

It reads what cargo reads for a build in DIR: .cargo/config and .cargo/config.toml there and in each directory above it,
and Cargo.toml there and above it, where a workspace's profiles stand, and the workspace root that DIR's Cargo.toml names
in package.workspace (control c177 (ze)). A profile's rustflags (a nightly feature) reach
rustc beside the harness's RUSTFLAGS, so they are refused, and so is the switch that allows them.
run_fuzz.sh calls it in the build's jail, so a file that cargo cannot see is not judged. Cargo's own home is the pinned
tree's and is not read here. One line per finding, "FILE: KEY: why". Exit 0: none; 1: findings; 2: a file cannot be read or judged, one line.

Python's reader knows TOML 1.0, and cargo takes some forms of TOML 1.1 as well: a file in such a form is exit 2, and its
line says how to write it.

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


def profile_flags(conf):
    """Each profile's rustflags, also those of its packages and of build-override."""
    for name, prof in (conf.get("profile") or {}).items() if isinstance(conf.get("profile"), dict) else ():
        if not isinstance(prof, dict):
            continue
        if "rustflags" in prof:
            yield f"profile.{name}.rustflags"
        for sub, v in (("package." + p, x) for p, x in (prof.get("package") or {}).items()) if isinstance(prof.get("package"), dict) else ():
            if isinstance(v, dict) and "rustflags" in v:
                yield f"profile.{name}.{sub}.rustflags"
        if isinstance(prof.get("build-override"), dict) and "rustflags" in prof["build-override"]:
            yield f"profile.{name}.build-override.rustflags"


class Unjudged(Exception):
    pass


def manifest_findings(conf):
    features = conf.get("cargo-features", [])
    if not isinstance(features, list) or not all(isinstance(x, str) for x in features):
        raise Unjudged("cargo-features is not a list of names")
    if "profile-rustflags" in features:
        yield "cargo-features", "profile-rustflags would let a profile's flags reach rustc past the harness's"
    for key in profile_flags(conf):
        yield key, "flags of a profile reach rustc past the harness's RUSTFLAGS"


def findings(conf):
    if isinstance(conf.get("unstable"), dict) and "profile-rustflags" in conf["unstable"]:
        yield "unstable.profile-rustflags", "it would let a profile's flags reach rustc past the harness's"
    for key in profile_flags(conf):
        yield key, "flags of a profile reach rustc past the harness's RUSTFLAGS"
    if "include" in conf:
        yield "include", "a file that it names is not read here; write its keys into this file"
    if isinstance(conf.get("alias"), dict) and "fuzz" in conf["alias"]:
        yield "alias.fuzz", "cargo would run it in place of cargo-fuzz"
    for name in conf["env"] if isinstance(conf.get("env"), dict) else ():
        if ENV.fullmatch(name):
            yield f"env.{name}", "it decides which programs, libraries or oracle the build uses"


TOML11 = ("cargo takes some TOML 1.1 forms that this reader does not: write an inline table { ... } on one line and without a"
          " comma after its last value, or as a [section] of its own")


def load(path):
    """The file's table, or None if there is none. Unjudged if it cannot be read."""
    try:
        with open(path, "rb") as f:
            return tomllib.load(f)
    except (FileNotFoundError, NotADirectoryError):
        return None
    except tomllib.TOMLDecodeError as e:
        raise Unjudged(f"cannot be read: {e}; {TOML11}")
    except (OSError, ValueError) as e:
        raise Unjudged(f"cannot be read: {e}")


def judged(path, judge):
    conf = load(path)
    if conf is None:
        return None, []
    try:
        return conf, list(judge(conf))
    except (TypeError, AttributeError) as e:
        raise Unjudged(f"a key has a value of a type that cargo would not take ({e})")


def main():
    d, bad, seen = os.path.abspath(sys.argv[1]), 0, set()
    files = []
    while True:
        files += [(os.path.join(d, ".cargo", "config"), findings), (os.path.join(d, ".cargo", "config.toml"), findings),
                  (os.path.join(d, "Cargo.toml"), manifest_findings)]
        if os.path.dirname(d) == d:
            break
        d = os.path.dirname(d)
    i = 0
    while i < len(files):
        path, judge = files[i]
        i += 1
        if os.path.realpath(path) in seen:
            continue
        seen.add(os.path.realpath(path))
        try:
            conf, found = judged(path, judge)
        except Unjudged as e:
            print(f"{path}: {e}")
            return 2
        for key, why in found:
            print(f"{path}: {key}: {why}")
            bad = 1
        # The fuzz crate's own workspace root, which need not stand above it, gives the profiles (control c177 (ze)).
        package = conf.get("package") if i == 3 and isinstance(conf, dict) else None
        if isinstance(package, dict) and "workspace" in package:
            root = package["workspace"]
            if not isinstance(root, str):
                print(f"{path}: package.workspace is not a path")
                return 2
            root = os.path.normpath(os.path.join(os.path.dirname(path), root, "Cargo.toml"))
            if not os.path.isfile(root):
                print(f"{path}: package.workspace names {root}, which cannot be read here")
                return 2
            files.append((root, manifest_findings))
    return bad


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:   # not a finding: Python's own exit code for this is 1
        print(f"{sys.argv[1] if len(sys.argv) > 1 else '?'}: this check itself failed: {type(e).__name__}: {e}")
        sys.exit(2)
