<!-- GENERATED FILE: DO NOT EDIT DIRECTLY. -->
<!-- Source: docs/go-native-capability-source.json | Generator: scripts/compatibility/generate_go_native_matrix.py -->

# Go-Native Capability Matrix

This document is the authoritative, machine-generated map of Go language, runtime, standard-library, tooling, and interop support in `haxe.go`.

## Authority Boundary

- **Release-scope authority:** [compatibility-support-matrix.md](compatibility-support-matrix.md) (`docs/compatibility-support-manifest.json`)
- **Native policy presets:** [native-policy-presets.md](native-policy-presets.md) (`docs/native-policy-presets.md`)
- **Boundary rule:** This matrix governs Go-native language, runtime, stdlib, tooling, and interop capability evidence. It does not expand the pre-1.0 portable beta release claim, which remains governed exclusively by docs/compatibility-support-manifest.json.
- **Coverage rule:** A capability is marked supported only when a Go developer can reason directly from Go semantics with typed API ownership, generated-shape tests, runtime or negative contract evidence, and explicit profile authority—not merely because a portable Haxe workaround exists.
- **As of:** `2026-12-14`

## Status Vocabulary

| Status | Meaning | Full Evidence Required |
| --- | --- | --- |
| `supported` | Go semantics are modeled by a typed API or compiler contract and verified by generated-shape tests, runtime or negative evidence, and explicit profile authority. | Yes (`typed_api` + `generated_shape_tests` + runtime/negative + `profile_authority`) |
| `partial` | A useful subset is implemented and tested, but concrete Go semantic or ergonomic gaps remain and are explicitly documented. | No (gaps/tracking required where applicable) |
| `experimental` | Implemented and exercised in dedicated tests or tools, but the surface or closure contract is still evolving and not yet stabilized. | No (gaps/tracking required where applicable) |
| `planned` | Recognized Go-native requirement on the roadmap with tracked Beads ownership, not yet implemented as a user-facing typed surface. | No (gaps/tracking required where applicable) |
| `excluded` | Deliberately unsupported in typed Go-native Haxe authoring due to safety, semantic-isolation, or ownership boundaries. | No (gaps/tracking required where applicable) |

## Summary Counts

Total tracked Go-native capabilities: **33** across **9** domains and **4** canonical Go-native examples.

| Status | Count |
| --- | ---: |
| `supported` | 20 |
| `partial` | 5 |
| `experimental` | 1 |
| `planned` | 3 |
| `excluded` | 4 |

| Domain | Capabilities |
| --- | ---: |
| `errors-results` — Errors and Results | 4 |
| `concurrency` — Concurrency | 6 |
| `data` — Data and Native Types | 6 |
| `control-flow` — Control Flow | 3 |
| `metadata` — Metadata and Source Boundaries | 3 |
| `stdlib` — Go Standard Library Facades | 2 |
| `tooling` — Tooling and Quality Gates | 3 |
| `external-packages` — External Go Packages | 2 |
| `unsafe-cgo` — Unsafe and CGO Boundaries | 4 |

## Capabilities by Domain

### Errors and Results (`errors-results`)

Go error values, multi-return (T, error) tuples, comma-ok patterns, and the boundary between Go panics and Haxe exceptions.

| ID | Go Concept | Status | Priority | Typed API | Shape Tests | Runtime / Negative Evidence | Profile Authority |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `go-result-error-facade` | (T, error) return convention mapped to go.Result<T> / go.Error via @:go.valueError | `supported` | `p0` | `src/go/Result.hx`, `src/go/Error.hx`, `src/go/Go.hx` | `test/snapshot/go_native/result_basic`, `test/snapshot/go_native/result_metal_monomorph`, `test/snapshot/go_native/error_result_mapping`, `test/snapshot/go_native/extern_value_error_result` | `examples/interop_smoke`, `test/snapshot/go_native/result_constructor_dce_full`, `test/snapshot/negative/go_metal_lane_fallback_result`, `test/snapshot/negative/go_result_not_portable_result` | go.Result<T> / go.Error or @:go.valueError extern declaration; axes: native_authority, native_specialization, native_fallback; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |
| `go-native-error-carrier` | Go error interface preserving concrete value, wrapped causes, and nil vs typed-nil distinction | `partial` | `p0` | `src/go/NativeError.hx`, `runtime/hxrt/native_error.go` | `test/snapshot/go_native/native_error_identity`, `test/snapshot/go_native/extern_native_error_vars`, `test/snapshot/go_native/extern_single_error_return` | `runtime/hxrt/native_error_test.go` | go.NativeError at typed Go extern boundaries; axes: native_authority, runtime_packaging; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |
| `go-tuple-multi-result-returns` | Multi-value Go returns (T1, T2, ...) and comma-ok destructuring | `partial` | `p0` | `src/reflaxe/go/GoCompiler.hx` | `test/snapshot/go_native/extern_tuple_return`, `test/snapshot/go_native/function_callback_tuple_return` | — | @:go.tupleReturn / @:go.tupleValueResults on typed Go externs and callbacks; axes: native_authority; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |
| `go-native-panic-catch-boundary` | Native Go panic remains fatal and is never intercepted by Haxe try/catch | `supported` | `p1` | `src/go/Go.hx`, `src/go/Chan.hx` | `test/snapshot/go_native/native_panic_not_haxe_catch`, `test/snapshot/go_native/goroutine_native_panic` | `test/snapshot/go_native/native_panic_not_haxe_catch`, `test/snapshot/go_native/goroutine_native_panic`, `runtime/hxrt/thread_test.go` | Any Go-native API or runtime operation that triggers a native Go panic; axes: native_authority; release: consistent with docs/concurrency-contract.md; Go-native APIs remain outside portable beta admission |

### Concurrency (`concurrency`)

Native goroutines, typed Go channels, blocking select, cancellation, and synchronization primitives.

| ID | Go Concept | Status | Priority | Typed API | Shape Tests | Runtime / Negative Evidence | Profile Authority |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `go-spawn-detached-goroutine` | go fn() detached goroutine execution | `supported` | `p0` | `src/go/Go.hx` | `test/snapshot/go_native/goroutine_smoke`, `test/snapshot/go_native/goroutine_native_shutdown`, `test/snapshot/go_native/goroutine_native_panic` | `examples/worker_pool_select`, `examples/pulseforge`, `examples/fluxproxy`, `test/go_tooling/flagship_gate_test.go`, `test/snapshot/negative/portable_native_import_error` | go.Go.spawn(fn); axes: native_authority, runtime_packaging; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |
| `go-chan-facade` | Buffered and unbuffered Go channels with send, recv, trySend, tryRecv, recvOr, and close | `supported` | `p0` | `src/go/Chan.hx`, `src/go/Go.hx` | `test/snapshot/go_native/channel_basic`, `test/snapshot/go_native/channel_metal_monomorph`, `test/snapshot/go_native/channel_try_recv`, `test/snapshot/go_native/channel_without_try_recv_dce_full` | `test/go_tooling/channel_gate_test.go`, `examples/worker_pool_select`, `examples/pulseforge`, `examples/fluxproxy`, `test/snapshot/negative/go_metal_lane_fallback_chan`, `test/snapshot/negative/metal_fallback_unmorphable_chan` | go.Chan<T> / go.Go.newChan<T>(buffer); axes: native_authority, native_specialization, native_fallback; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |
| `select-priority-polling-helpers` | Non-blocking sequential tryRecv/trySend helper branching over 1 or 2 go.Chan<T> handles | `supported` | `p0` | `src/go/PriorityPoll.hx`, `src/go/Select.hx` | `test/snapshot/go_native/priority_poll_helpers`, `test/snapshot/go_native/select_helpers`, `test/snapshot/go_native/select_metal_monomorph`, `test/snapshot/go_native/channel_select_handshake` | `test/snapshot/go_native/priority_poll_helpers`, `examples/worker_pool_select`, `examples/pulseforge`, `examples/fluxproxy` | go.PriorityPoll (and compatibility go.Select helper aliases) over go.Chan<T>; axes: native_authority, native_specialization, native_fallback; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |
| `select-native-go-dsl` | Native blocking/non-blocking Go select statement with pseudo-random ready-case choice and comma-ok receive | `supported` | `p0` | `src/go/Select.hx`, `src/reflaxe/go/macros/GoSelectMacro.hx` | `test/snapshot/core/ast_select_stmt_printer`, `test/snapshot/go_native/select_dsl_basic`, `test/snapshot/go_native/select_dsl_metal`, `test/snapshot/go_native/select_dsl_opt_none` | `test/snapshot/go_native/select_dsl_basic`, `test/snapshot/go_native/select_dsl_metal`, `test/snapshot/go_native/select_dsl_opt_none`, `test/go_tooling/select_dsl_gate_test.go`, `test/snapshot/negative/select_dsl_empty`, `test/snapshot/negative/select_dsl_duplicate_default`, `test/snapshot/negative/select_dsl_unknown_clause`, `test/snapshot/negative/select_dsl_wrong_arity`, `test/snapshot/negative/select_dsl_non_channel`, `test/snapshot/negative/select_dsl_send_type_mismatch`, `test/snapshot/negative/select_dsl_direct_intrinsic` | go.Select.run(...) macro DSL over go.Chan<T>; axes: native_authority, native_specialization, strict_policy; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |
| `native-go-channel-carrier-interop` | Real Go channel types passable to stdlib APIs like signal.Notify and readable from fields like time.Ticker.C | `supported` | `p0` | `src/go/NativeChan.hx`, `src/go/NativeRecvChan.hx`, `src/go/NativeSendChan.hx`, `src/go/NativeValue.hx` | `test/snapshot/core/ast_channel_send_recv_printer`, `test/snapshot/go_native/native_chan_signal_ticker`, `test/snapshot/go_native/native_chan_ops` | `test/snapshot/go_native/native_chan_signal_ticker`, `test/snapshot/go_native/native_chan_ops`, `test/go_tooling/native_chan_gate_test.go`, `test/snapshot/negative/native_chan_recv_on_send_only`, `test/snapshot/negative/native_chan_send_on_recv_only`, `test/snapshot/negative/native_value_unsupported`, `test/snapshot/negative/native_chan_method_value` | go.NativeChan<T>, go.NativeRecvChan<T>, go.NativeSendChan<T>, and go.NativeValue<T> at explicit Go interop boundaries; axes: native_authority, native_specialization; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |
| `go-sync-atomic-cancellation-surfaces` | Go sync.Mutex/WaitGroup/Once, sync/atomic, and context.WithCancel/WithTimeout | `planned` | `p1` | — | — | — | Planned typed go.* synchronization and context cancellation facades; axes: native_authority; release: not implemented; excluded from current release claim |

### Data and Native Types (`data`)

Native slices, maps, exact Go integer widths, reflection-safe any carriers, pointers, structs, tags, and interfaces.

| ID | Go Concept | Status | Priority | Typed API | Shape Tests | Runtime / Negative Evidence | Profile Authority |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `go-slice-map-facades` | Typed Go slices and comparable-key Go maps in explicit native modules | `supported` | `p0` | `src/go/Slice.hx`, `src/go/Map.hx`, `src/go/Go.hx` | `test/snapshot/go_native/slice_map_basic`, `test/snapshot/go_native/slice_map_metal_monomorph`, `test/snapshot/go_native/native_boundary_collections_strict`, `test/snapshot/go_native/auto_collections_result_runtime` | `examples/pulseforge`, `examples/fluxproxy`, `test/go_tooling/flagship_gate_test.go`, `test/snapshot/negative/go_metal_lane_fallback_slice`, `test/snapshot/negative/go_metal_lane_fallback_map`, `test/snapshot/negative/go_metal_lane_fallback_map_noncomparable_key` | go.Slice<T> / go.Map<K, V> (and Go.newSlice / Go.newMap); axes: native_authority, native_specialization, native_fallback, auto_planner; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |
| `go-native-slice-interop` | Raw Go []T, []byte, and []string slice headers at extern boundaries | `supported` | `p1` | `src/go/NativeSlice.hx`, `src/go/NativeStringSlice.hx` | `test/snapshot/go_native/native_slice_boundary`, `test/snapshot/go_native/native_byte_slice_boundary`, `test/snapshot/go_native/native_slice_element_projection` | `test/snapshot/go_native/native_slice_boundary`, `test/snapshot/go_native/native_byte_slice_boundary` | go.NativeSlice<T> / go.NativeStringSlice extern boundary types; axes: native_authority; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |
| `go-native-numeric-carriers` | Go byte, int64, uint, uint16, uint32, and uintptr without silent Haxe Int coercion | `supported` | `p1` | `src/go/NativeByte.hx`, `src/go/NativeInt64.hx`, `src/go/NativeUint.hx`, `src/go/NativeUint16.hx`, `src/go/NativeUint32.hx`, `src/go/NativeUintptr.hx` | `test/snapshot/go_native/native_int64_boundary`, `test/snapshot/go_native/native_unsigned_boundary`, `test/snapshot/go_native/native_uintptr_boundary` | `test/snapshot/go_native/native_int64_boundary`, `test/snapshot/go_native/native_unsigned_boundary`, `test/snapshot/negative/native_byte_arithmetic`, `test/snapshot/negative/native_int64_to_int_rejected`, `test/snapshot/negative/native_uint32_arithmetic`, `test/snapshot/negative/native_uintptr_arithmetic` | go.NativeByte / NativeInt64 / NativeUint* / NativeUintptr boundary types; axes: native_authority; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |
| `go-native-any-and-map` | Native Go any and map[string]any values compatible with text/template and encoding/json | `supported` | `p1` | `src/go/NativeAny.hx`, `src/go/NativeAnyMap.hx` | `test/snapshot/go_native/native_any_value_types`, `test/snapshot/go_native/native_any_template_data`, `test/snapshot/go_native/native_any_map_reads` | `test/snapshot/go_native/native_any_template_data`, `test/snapshot/go_native/native_any_map_reads`, `test/snapshot/negative/native_any_value_non_extern`, `test/snapshot/negative/native_any_value_nullable`, `test/snapshot/negative/native_any_map_get_value` | go.NativeAny / go.NativeAnyMap explicit Go-native data carriers; axes: native_authority; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |
| `go-native-pointer-box` | Go *int, *string, *bool, and *map[string]any out-parameters for scanners and decoders | `partial` | `p1` | `src/go/NativePointer.hx` | `test/snapshot/go_native/native_scalar_pointer` | `test/snapshot/go_native/native_scalar_pointer`, `test/snapshot/negative/native_scalar_pointer_unsupported`, `test/snapshot/negative/native_scalar_pointer_nullable` | go.NativePointer<T> at typed extern boundaries; axes: native_authority; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |
| `go-exported-structs-tags-interfaces` | Exported-field Go structs with struct tags, explicit zero/nil values, and structural Go interface satisfaction | `planned` | `p1` | — | — | — | Planned Go-native struct/tag/interface declarations; axes: native_authority; release: not implemented; excluded from current release claim |

### Control Flow (`control-flow`)

Go-specific control flow including defer, select AST/lowering, and panic/recover boundaries.

| ID | Go Concept | Status | Priority | Typed API | Shape Tests | Runtime / Negative Evidence | Profile Authority |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `go-control-flow-ast-printers` | Structured Go AST nodes for go, defer, chan send/recv, select, and composite literals | `supported` | `p1` | `src/reflaxe/go/ast/GoAST.hx`, `src/reflaxe/go/ast/GoASTPrinter.hx`, `src/reflaxe/go/ast/GoChannelDirection.hx` | `test/snapshot/core/ast_go_defer_stmt_printer`, `test/snapshot/core/ast_channel_send_recv_printer`, `test/snapshot/core/ast_select_stmt_printer`, `test/snapshot/core/ast_structured_composite_control_printer` | `test/snapshot/core/ast_go_defer_stmt_printer`, `test/snapshot/core/ast_select_stmt_printer`, `test/snapshot/negative/ast_invalid_go_operator`, `test/snapshot/negative/ast_invalid_go_type` | Compiler GoAST IR shared across all profiles; axes: strict_policy; release: internal compiler IR foundation; release admission remains governed by compatibility-support-manifest.json |
| `go-defer-surface` | Go function-scoped defer cleanup statement | `planned` | `p1` | — | `test/snapshot/core/ast_go_defer_stmt_printer` | — | Planned typed go.Go.defer surface in explicit Go-native modules; axes: native_authority; release: not implemented; excluded from current release claim |
| `go-panic-recover-control-flow` | Catching native Go panics through Haxe try/catch blocks | `excluded` | `p2` | — | `test/snapshot/go_native/native_panic_not_haxe_catch` | `test/snapshot/go_native/native_panic_not_haxe_catch`, `test/snapshot/go_native/goroutine_native_panic`, `runtime/hxrt/thread_test.go` | Excluded across both portable and metal presets; axes: native_authority; release: explicitly excluded by docs/concurrency-contract.md |

### Metadata and Source Boundaries (`metadata`)

Explicit Go-native module authority, extern binding metadata, build constraints, and native policy axes.

| ID | Go Concept | Status | Priority | Typed API | Shape Tests | Runtime / Negative Evidence | Profile Authority |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `go-native-module-boundary` | Explicit module-level Go-native opt-in and preset-independent policy resolution | `supported` | `p0` | `src/reflaxe/go/ProfileResolver.hx`, `src/reflaxe/go/macros/NativeAuthorityGate.hx`, `src/reflaxe/go/macros/NativeBoundaryEnforcer.hx`, `src/reflaxe/go/macros/PortableNativeImportGate.hx` | `test/snapshot/go_native/explicit_policy_equivalence`, `test/snapshot/go_native/metal_preset_equivalence`, `test/snapshot/core/native_boundary_guarded_authority`, `test/snapshot/core/report_artifacts_native_policy_overrides` | `test/test_metal_preset_retention_contract.py`, `test/test_metal_graduation_contract.py`, `examples/interop_smoke`, `examples/worker_pool_select`, `test/snapshot/negative/native_authority_guarded_metal`, `test/snapshot/negative/portable_native_import_error`, `test/snapshot/negative/native_fallback_conflict`, `test/snapshot/negative/native_specialization_invalid` | @:goNative / @:goMetal metadata and -D reflaxe_go_native_* defines; axes: native_authority, native_specialization, native_fallback, strict_policy; release: metal preset is compatibility-only in docs/compatibility-support-manifest.json; portable_default is admitted for named portable operations |
| `go-extern-metadata-surface` | Declarative Go package imports, symbol names, receivers, value structs, and ABI annotations | `supported` | `p0` | `src/reflaxe/go/GoCompiler.hx`, `src/reflaxe/go/ast/GoImportPath.hx` | `test/snapshot/go_native/extern_metadata_mapping`, `test/snapshot/go_native/extern_value_error_result`, `test/snapshot/go_native/extern_struct_value_abi`, `test/snapshot/go_native/extern_named_scalar_value_abi`, `test/snapshot/go_native/import_static_symbol_name` | `examples/interop_smoke`, `test/snapshot/go_native/extern_named_scalar_field_abi`, `test/snapshot/negative/ast_invalid_go_import_path`, `test/snapshot/negative/extern_value_field_wrong_type`, `test/snapshot/negative/extern_value_field_nullable` | @:go.* extern metadata declarations; axes: native_authority, strict_policy; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |
| `go-build-constraints-metadata` | //go:build file-level platform and tag constraints | `supported` | `p1` | `src/reflaxe/go/GoCompiler.hx` | `test/snapshot/core/typed_go_build_constraints`, `test/snapshot/core/typed_go_build_constraint_constants`, `test/snapshot/core/go_file_name_build_constraints` | `test/snapshot/core/typed_go_build_constraint_recovery`, `test/snapshot/negative/go_build_constraint_invalid`, `test/snapshot/negative/go_build_constraint_module_conflict`, `test/snapshot/negative/go_build_constraint_main` | @:goBuildConstraint module metadata; axes: build_constraints; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |

### Go Standard Library Facades (`stdlib`)

Typed std/go/* facades over Go standard-library packages.

| ID | Go Concept | Status | Priority | Typed API | Shape Tests | Runtime / Negative Evidence | Profile Authority |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `go-stdlib-baseline-facades` | Typed std/go/* wrappers for fmt.Println, time.Time, context.Background, and net/http.StatusText | `supported` | `p0` | `std/go/Fmt.hx`, `std/go/Time.hx`, `std/go/Context.hx`, `std/go/ContextPkg.hx`, `std/go/Http.hx` | `test/snapshot/go_native/extern_metadata_mapping` | `examples/interop_smoke`, `test/snapshot/negative/portable_native_import_error` | std/go/*.hx public Go-native facades; axes: native_authority; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |
| `go-stdlib-core-product-facades` | Typed facades for os, io, net/http client/server, time timers/tickers, os/signal, encoding/json, and database/sql | `partial` | `p1` | `std/go/Fmt.hx`, `std/go/Time.hx`, `std/go/Context.hx`, `std/go/Http.hx` | `test/snapshot/go_native/extern_metadata_mapping` | `examples/interop_smoke` | std/go/*.hx facades vs consumer-owned @:go.import externs; axes: native_authority; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |

### Tooling and Quality Gates (`tooling`)

Existing Go module mode, Go vet/race/checkptr/staticcheck/govulncheck gates, and extern generation tooling.

| ID | Go Concept | Status | Priority | Typed API | Shape Tests | Runtime / Negative Evidence | Profile Authority |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `go-existing-module-mode` | Emitting generated Go packages inside a host go.mod repository with ownership confinement | `supported` | `p1` | `src/reflaxe/go/CompilerInit.hx` | `test/snapshot/core/go_module_runtime_import_path` | `test/test_existing_module_preservation.py`, `test/test_existing_module_package_output.py`, `test/test_existing_module_structured_build.py`, `test/test_generated_output_confinement.py`, `test/snapshot/negative/post_generation_go_build_failure` | Existing-module build defines (-D go_output, host go.mod preservation, package output); axes: runtime_packaging; release: contract-tested tooling lane; portable beta release scope remains governed by compatibility-support-manifest.json |
| `go-tooling-static-race-gates` | Standard Go safety, race-detector, pointer-check, static-analysis, and vulnerability gates | `supported` | `p1` | `scripts/security/run-go-tooling-gates.py` | `test/test_go_tooling_gate_contract.py` | `test/test_go_tooling_gate_semantics.py`, `test/go_tooling/channel_gate_test.go`, `test/go_tooling/flagship_gate_test.go` | Repository CI and release tooling gate; axes: strict_policy, runtime_packaging; release: release-contract quality gate; supports compatibility-support-manifest.json evidence |
| `goextern-binding-generator` | Automated Haxe extern generation from Go packages via go/packages | `experimental` | `p1` | `tools/goextern/main.go`, `tools/goextern/writer.go`, `tools/goextern/graph.go` | `test/run-goextern-fixtures.py`, `test/test_goextern_ci_gate_contract.py` | `test/test_goextern_cross_package_e2e.py`, `tools/goextern/main_test.go` | dev:goextern generator emitting typed @:go.* externs; axes: native_authority; release: experimental tooling; outside portable beta release claim |

### External Go Packages (`external-packages`)

Typed interop with third-party and standard Go packages via extern metadata, value/callback ABI, and variadics.

| ID | Go Concept | Status | Priority | Typed API | Shape Tests | Runtime / Negative Evidence | Profile Authority |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `go-external-package-externs` | Calling exported Go package functions, methods, callbacks, value structs, and named scalars | `supported` | `p0` | `src/reflaxe/go/GoCompiler.hx` | `test/snapshot/go_native/extern_metadata_mapping`, `test/snapshot/go_native/extern_struct_value_abi`, `test/snapshot/go_native/extern_struct_zero_value`, `test/snapshot/go_native/extern_method_value`, `test/snapshot/go_native/function_callback_boundary` | `examples/interop_smoke`, `test/snapshot/go_native/extern_named_scalar_value_abi`, `test/snapshot/go_native/function_callback_native_string`, `test/snapshot/negative/extern_value_field_wrong_type`, `test/snapshot/negative/extern_value_field_nullable` | Typed @:go.import extern declarations for stdlib or independent third-party Go packages; axes: native_authority, strict_policy; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |
| `go-extern-variadic-boundary` | Go variadic parameters (...T, ...any) and slice spreading at extern call sites | `partial` | `p0` | `src/reflaxe/go/GoCompiler.hx`, `src/go/NativeAny.hx` | `test/snapshot/go_native/extern_variadic_rest`, `test/snapshot/go_native/extern_typed_variadic_rest`, `test/snapshot/go_native/extern_rest_array_boundary`, `test/snapshot/go_native/extern_variadic_error_slice` | `test/snapshot/go_native/extern_variadic_nested_call` | haxe.Rest<T> parameters on @:go.import extern declarations; axes: native_authority; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |

### Unsafe and CGO Boundaries (`unsafe-cgo`)

Constrained syscall buffer addressing, unsafe.Pointer exclusions, raw __go__ confinement, and CGO boundaries.

| ID | Go Concept | Status | Priority | Typed API | Shape Tests | Runtime / Negative Evidence | Profile Authority |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `go-native-syscall-buffer-address` | Passing &buf[0] as uintptr directly in a syscall.Syscall call without general unsafe.Pointer | `supported` | `p2` | `src/go/NativeUintptr.hx`, `src/go/NativeSlice.hx` | `test/snapshot/go_native/native_syscall_buffer_address`, `test/snapshot/go_native/native_syscall_address_unsafe_name` | `test/snapshot/go_native/native_syscall_buffer_address`, `test/snapshot/negative/native_syscall_address_int_arithmetic`, `test/snapshot/negative/native_syscall_address_return`, `test/snapshot/negative/native_syscall_address_local`, `test/snapshot/negative/native_syscall_address_bind` | Direct syscall extern call argument taking NativeUintptr buffer address; axes: native_authority, strict_policy; release: outside portable beta release claim (governed by compatibility-support-manifest.json) |
| `go-general-unsafe-pointer` | General Go unsafe.Pointer casts and uintptr arithmetic | `excluded` | `p2` | — | — | `test/snapshot/negative/native_syscall_address_int_arithmetic`, `test/snapshot/negative/native_uintptr_arithmetic` | Excluded across all presets and modules; axes: strict_policy; release: explicitly excluded |
| `raw-go-injection-escape` | Embedding raw Go code strings via reflaxe.go.macros.GoInjection.__go__ | `excluded` | `p0` | `src/reflaxe/go/macros/GoInjection.hx`, `src/reflaxe/go/macros/StrictModeEnforcer.hx` | `test/snapshot/core/strict_mode_injection_allow_raw` | `test/test_raw_injection_hygiene_contract.py`, `test/snapshot/negative/strict_mode_injection`, `test/snapshot/negative/go_metal_lane_injection`, `test/snapshot/negative/metal_profile_injection`, `test/snapshot/negative/strict_examples_injection` | Framework-only @:goAllowRaw escape; forbidden in app, example, and @:goNative code; axes: strict_policy, native_authority; release: explicitly excluded from user-facing APIs |
| `cgo-interop-boundary` | Authoring inline C preambles and import "C" directly from Haxe source | `excluded` | `p2` | — | — | `docs/existing-go-module-mode.md` | Excluded from Haxe source authoring; external CGO Go packages bind through @:go.import in existing-module mode; axes: build_constraints, runtime_packaging; release: explicitly excluded; pure-Go output remains the compiler contract |

## Gaps and Follow-Up Tracking

Every `partial`, `planned`, `experimental`, and `excluded` capability states its explicit semantic gap and any tracked Beads follow-up work.

| ID | Status | Priority | Gaps / Boundaries | Follow-Up Beads |
| --- | --- | --- | --- | --- |
| `go-native-error-carrier` | `partial` | `p0` | Static extern error variable identity and explicit native root equality/classification ergonomics (errors.Is / errors.As) are still being finalized.; First-class native Go error creation and comma-ok destructuring remain open. | `haxe_go-vfp.9.2`, `haxe_go-vfp.9.2.2`, `haxe_go-vfp.9.2.3` |
| `go-tuple-multi-result-returns` | `partial` | `p0` | No first-class Haxe syntax for authoring multi-return Go functions or native comma-ok destructuring outside extern tuple carriers.; Go IR multi-result modeling is still being generalized in haxe_go-vfp.8.4. | `haxe_go-vfp.9.2`, `haxe_go-vfp.8.4` |
| `go-sync-atomic-cancellation-surfaces` | `planned` | `p1` | Only context.Context and context.Background exist in std/go today; cancellation functions, WaitGroup, Mutex, and Go-native atomic wrappers are not yet published. | `haxe_go-vfp.9.4`, `haxe_go-vfp.9.6` |
| `go-native-pointer-box` | `partial` | `p1` | Admits only Int, String, Bool, and go.NativeAnyMap; arbitrary struct/slice pointers, taking the address of existing locals/fields, and general nil pointer modeling remain open. | `haxe_go-vfp.9.5` |
| `go-exported-structs-tags-interfaces` | `planned` | `p1` | Haxe-authored classes emit unexported Go fields and do not yet support Go struct tags or reflection-visible exported struct types.; Go extern interface satisfaction checking from method sets is still in progress (haxe_go-vfp.8.4.1). | `haxe_go-vfp.9.5`, `haxe_go-vfp.8.4`, `haxe_go-vfp.8.4.1`, `haxe_go-37b9` |
| `go-defer-surface` | `planned` | `p1` | GoDefer exists in GoASTPrinter, but no public typed Haxe defer API or runtime/panic-order test suite is published yet. | `haxe_go-vfp.9.4` |
| `go-panic-recover-control-flow` | `excluded` | `p2` | Converting native Go panics into Haxe exceptions would violate Go failure semantics and mask fatal bugs such as send-on-closed-channel or nil dereferences. | — |
| `go-stdlib-core-product-facades` | `partial` | `p1` | Most Go standard-library packages do not yet ship first-party std/go/* facades and must be bound manually via @:go.import externs.; go.Fmt.println Haxe String value preservation is tracked separately in haxe_go-vfp.9.6.1. | `haxe_go-vfp.9.6`, `haxe_go-vfp.9.6.1` |
| `goextern-binding-generator` | `experimental` | `p1` | Cross-root dependency closure unification (haxe_go-f58k) and the full typed external Go-package binding workflow (haxe_go-vfp.9.7) are still evolving. | `haxe_go-vfp.9.7`, `haxe_go-f58k` |
| `go-extern-variadic-boundary` | `partial` | `p0` | Typed haxe.Rest<go.NativeAny> variadic default ergonomics (haxe_go-eg9v) and spreading Array<Dynamic> by value into Go ...any (haxe_go-8jhy) remain open. | `haxe_go-eg9v`, `haxe_go-8jhy` |
| `go-general-unsafe-pointer` | `excluded` | `p2` | Arbitrary pointer arithmetic violates Go GC safety and checkptr rules; narrow platform needs must use a checked boundary like constrained syscall buffer addressing. | — |
| `raw-go-injection-escape` | `excluded` | `p0` | Raw string injection bypasses Haxe typing, import tracking, and Go AST validation; use typed go.* APIs or @:go.* externs instead. | — |
| `cgo-interop-boundary` | `excluded` | `p2` | Emitting arbitrary C preambles from Haxe is outside haxe.go's typed Go AST contract; use @:goBuildConstraint("cgo") / @:goBuildConstraint("!cgo") with Go-side packages when a host Go project links a CGO library. | — |

## Canonical Examples Alignment

Every example declaring the `go-native-metal` surface in `examples/qa-manifest.json` maps to `p0` or `p1` capabilities in this matrix.

| Example | Tier | Lanes | Capabilities | Alignment |
| --- | --- | --- | --- | --- |
| `examples/interop_smoke` | `capability-showcase` | `default`, `ci` | `go-result-error-facade`, `go-native-module-boundary`, `go-extern-metadata-surface`, `go-stdlib-baseline-facades`, `go-external-package-externs`, `raw-go-injection-escape` | Proves preset-neutral typed Go externs, @:go.valueError -> go.Result<T>, and starter std/go/* facades without raw __go__. |
| `examples/worker_pool_select` | `capability-showcase` | `default`, `ci` | `go-spawn-detached-goroutine`, `go-chan-facade`, `select-priority-polling-helpers`, `select-native-go-dsl`, `go-native-module-boundary`, `raw-go-injection-escape` | Exercises goroutines, go.Chan<T>, and deterministic priority polling today alongside the native go.Select.run(...) DSL. |
| `examples/pulseforge` | `flagship-application` | `ci` | `go-spawn-detached-goroutine`, `go-chan-facade`, `select-priority-polling-helpers`, `go-slice-map-facades`, `go-native-module-boundary`, `go-tooling-static-race-gates`, `raw-go-injection-escape` | Flagship observability pipeline proving explicit Go-native worker/channel/collection hot paths under metal collection-purity and Go race/tooling gates. |
| `examples/fluxproxy` | `flagship-application` | `ci` | `go-spawn-detached-goroutine`, `go-chan-facade`, `select-priority-polling-helpers`, `go-slice-map-facades`, `go-native-module-boundary`, `go-tooling-static-race-gates`, `raw-go-injection-escape` | Flagship proxy pipeline keeping one domain contract across portable/core and explicit Go-native worker variants without raw __go__. |

## Regenerating and Checking

```bash
npm run compatibility:go-native:generate
npm run compatibility:go-native:verify
python3 test/test_go_native_capability_matrix.py
```
