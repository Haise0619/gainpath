# Pose preprocessing optimization adopted — 29 November 2026

The owner completed both Xiaomi Reach & Tap Profile trials and accepted the optimized performance. The retained change removes temporary RGB/coordinate records in the shared bilinear sampler and writes the same channel values directly into the model tensor. The sampler's three channel scalars are private to each synchronous preprocessing call; no source image retention is introduced.

## Measured result

Both physical runs used the same Xiaomi, OpenCL backend, model assets and profiling flags. These are sequential observational runs, not a randomized study. Means are cumulative across each captured session; p95 values below are the final rolling300-result windows, not whole-session percentiles. Application callback-to-delivery age is not sensor exposure-to-screen latency.

| Metric | Baseline | Optimized |
| --- | ---: | ---: |
| Preprocessing mean |37.51ms|8.29ms|
| Worker pipeline mean |63.66ms|31.73ms|
| Result delivery age mean |81.25ms|41.96ms|
| Result delivery age rolling p95 |126.05ms|63.83ms|
| Native inference mean |13.31ms|12.98ms|
| Final interval delivered result rate |14.60fps|28.79fps|

Baseline retained final snapshot:604 processed/603 delivered. Optimized final snapshot:1410 processed/delivered. Early baseline log entries were evicted before retrieval; later snapshots retain cumulative means and rolling windows. Owner confirmed successful full40-second rounds and improved experience. These observations establish local performance acceptance, not general model-accuracy improvement across every exercise or camera condition.

## Preserved contracts and validation

YUV conversion coefficients, clipping, interpolation operation order, Float32 tensor rounding, model bytes, resolution, geometry, confidence/freshness thresholds, exercise counting, score and reward rules remain unchanged by this optimization.96 full-model tensor comparisons and192 deterministic format/rotation/stride/border comparisons are bit-identical to the frozen reference. The earlier startup recovery change is present identically in both compared builds; no further rule relaxation is part of this optimization.

Verification:19 focused tensor/geometry checks;285 affected Mobile checks with profiling flags(3 optional skips);283 affected checks with diagnostics disabled(5 optional skips);407 shared Pose checks under the correct Dart runner; scoped Flutter Analyze; Profile builds; independent static review. All required checks pass. An initial attempt to run the pure-Dart package through flutter test timed out in CLI subprocesses; it was corrected to dart test and all407 passed. A lookup-table alternative was slower and was discarded. Retained host benchmark results are separate from the physical measurements.

## Source scope

- apps/mobile/lib/infrastructure/pose/blazepose_geometry.dart: equivalent direct-channel sampling.
- apps/mobile/test/blazepose_preprocessing_hot_path_test.dart: deterministic edge-case equivalence coverage.
- apps/mobile/lib/infrastructure/pose/reach_tap_pose_camera.dart: optional scalar measurement wiring, disabled by default.
- apps/mobile/lib/infrastructure/pose/pose_performance_reporter.dart and its test: bounded scalar-only stage reporting, no images or coordinate arrays.

## Installation and operation

Everyday validation remains Profile/AOT, matching the accepted physical mode. The final Profile build explicitly sets GAINPATH_REACH_TAP_PROFILE=false and GAINPATH_POSE_QUALITY_DEBUG=false, removing temporary measurement reporting. It is not represented as a production-signed Release APK. No release-signing configuration was changed. Debug development builds are a different execution mode and are not the basis of these accepted timings.

The ordinary pre-test APK, measured baseline Profile, optimized measurement Profile and raw scalar comparison evidence are retained in the owner's private workspace pose-performance directory. Final APK hash, installation timestamp and preserved identity are recorded in adoption-install-verification.json. Installation uses the same package/signing identity and adb install -r; no data clear, uninstall, app auto-launch, Firebase change, cloud upload or database mutation is performed. Physical acceptance of other exercise views remains separate.

## Final adoption verified

On29 November2026 at16:42:23MYT, the accepted optimized no-measurement Profile APK was installed in place and its installed SHA-256 verified as `d10bee833400bccd59f57778c592901bd2105d1930c7eef3cc15dc206aa02897`. The bundled model hashes match the measured optimized/baseline APKs. The AOT app library no longer contains the temporary `REACH_TAP_PERFORMANCE` reporting tag; no debug kernel is packaged. Same signing identity, UID and original first-install time were preserved. No application data clear or automatic launch occurred. This closes local adoption; the owner's accepted physical measurements were made with the otherwise equivalent instrumented Profile build, not remeasured after disabling instrumentation.
