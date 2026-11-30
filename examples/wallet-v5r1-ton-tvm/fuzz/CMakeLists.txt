# Builds only the Lean oracle, as a shared library, for the Python driver (fuzz/run_fuzz.sh
# --lang ton-tvm passes a trusted copy of the spec project built from spec/challenge only).
cmake_minimum_required(VERSION 3.20)
project(wallet_v5r1_ton_tvm_oracle LANGUAGES C CXX)

set(FV_HARNESS_DIR "" CACHE PATH "Harness checkout (provides fuzz/LeanOracle.cmake)")
set(LEAN_PROJECT "" CACHE PATH "Trusted copy of the spec project")
set(LEAN_BIN_DIR "" CACHE PATH "Lean toolchain bin directory")

include("${FV_HARNESS_DIR}/fuzz/LeanOracle.cmake")

lean_oracle_library(wallet_oracle_static
  LEAN_PROJECT "${LEAN_PROJECT}"
  LEAN_BIN_DIR "${LEAN_BIN_DIR}"
  PACKAGE fv_wallet_v5
  LEAN_LIB WalletV5R1Spec
  INIT_MODULES WalletV5R1Spec.Oracle)

# run_fuzz.sh --lang ton-tvm builds the target <fuzz target>_oracle.
lean_oracle_shared(diff_wallet_oracle ORACLE wallet_oracle_static)
