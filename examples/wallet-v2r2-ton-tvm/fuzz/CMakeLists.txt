cmake_minimum_required(VERSION 3.20)
project(wallet_v2r2_ton_tvm_oracle LANGUAGES C CXX)

set(FV_HARNESS_DIR "" CACHE PATH "Harness checkout (provides fuzz/LeanOracle.cmake)")
set(LEAN_PROJECT "" CACHE PATH "Trusted copy of the spec project")
set(LEAN_BIN_DIR "" CACHE PATH "Lean toolchain bin directory")

include("${FV_HARNESS_DIR}/fuzz/LeanOracle.cmake")

lean_oracle_library(wallet_oracle_static
  LEAN_PROJECT "${LEAN_PROJECT}"
  LEAN_BIN_DIR "${LEAN_BIN_DIR}"
  PACKAGE fv_wallet_v2
  LEAN_LIB WalletV2R2Spec
  INIT_MODULES WalletV2R2Spec.Oracle)

lean_oracle_shared(diff_wallet_oracle ORACLE wallet_oracle_static)
