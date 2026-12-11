# Differential fuzzer for the pre-trade risk check: production Go (impl/, a cgo c-archive) vs the Lean
# oracle exported from the locked spec project. Configured by the harness (fuzz/run_fuzz.sh --lang go),
# which builds the Go archive with the pinned Go toolchain (coverage-instrumented for libFuzzer) and
# passes it as GO_IMPL_ARCHIVE, with a trusted copy of the spec project built from spec/challenge only.
cmake_minimum_required(VERSION 3.20)
project(risk_limit_go_diff_fuzz LANGUAGES C CXX)

set(FV_HARNESS_DIR "" CACHE PATH "Harness checkout (provides fuzz/LeanOracle.cmake)")
set(LEAN_PROJECT "" CACHE PATH "Trusted copy of the spec project")
set(LEAN_BIN_DIR "" CACHE PATH "Lean toolchain bin directory")
set(GO_IMPL_ARCHIVE "" CACHE FILEPATH "The Go implementation as a c-archive (fuzz/run_fuzz.sh --lang go)")
if(NOT GO_IMPL_ARCHIVE)
  message(FATAL_ERROR "GO_IMPL_ARCHIVE is not set: build with fuzz/run_fuzz.sh --lang go")
endif()

include("${FV_HARNESS_DIR}/fuzz/LeanOracle.cmake")

lean_oracle_library(risk_oracle
  LEAN_PROJECT "${LEAN_PROJECT}"
  LEAN_BIN_DIR "${LEAN_BIN_DIR}"
  PACKAGE fv_risk_limit
  LEAN_LIB RiskSpec
  INIT_MODULES RiskSpec.Oracle)

add_diff_fuzzer(diff_risk
  BINDING "${CMAKE_CURRENT_SOURCE_DIR}/binding.hpp"
  ORACLE risk_oracle
  LINK_LIBRARIES "${GO_IMPL_ARCHIVE}" pthread)
