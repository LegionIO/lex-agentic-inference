# Changelog

## [0.2.6] - 2026-12-30
### Fixed
- Resolve only the matching pending active inference. Atomically claim each record before training, refuse duplicate resolutions, and preserve in-flight records during capacity pruning without locking the model.

## [0.2.5] - 2026-12-26
### Fixed
- Fully qualify inference capacity constants and exercise native logging through real helper resolution.
- Report specific free-energy minimization refusals, terminal hypothesis evaluations at info level, and attractor cardinality in density-map traces.

## [0.2.4] - 2026-12-24
### Fixed
- Validate the expectation violation timer interval at startup and the retention threshold at sweep time. A bad interval no longer blocks a manual sweep, and an invalid threshold leaves records intact until corrected.

## [0.2.3] - 2026-12-24
### Added
- Configure `expectation_violation.threshold_seconds` separately from its sweep interval. Retain the one-hour default and explicit per-call thresholds. Invalid configured values leave existing violations intact.

## [0.2.2] - 2026-12-22
### Added
- Make the ten remaining Inference timers configurable under their component settings. Validate positive whole seconds before scheduling and keep all prior defaults and targets.
- Trace actor schedules, evidence selection, ranking and capacity decisions with the native framework logger.
- Log completed predictions, grades, belief revisions and other state changes at info level. Report refused operations and handled errors at warning level.
- Keep complete prediction and hypothesis IDs for correlation. Summarize forecast selection and grades without copying the episode or owner fields into the log.

## [0.2.1] - 2026-12-18
### Added
- Configure Bayesian priors, probability bounds, decay, capacity, evidence history, ranking size and staleness under `extensions.agentic.inference.bayesian`. Use the same bounds for projected and observed updates.
- Configure reporting thresholds for Bayesian and hypothesis confidence labels separately from hypothesis verdicts. Allow a default hypothesis domain and a prediction expiration interval independent of prediction lifetime.
- Read live forecast limits, prediction retention, confidence and query windows, and hypothesis capacities and report sizes from `extensions.agentic.inference`. Register extension defaults before host discovery so standalone clients and GAIA share the native settings helper. Nested settings and reload support require `legion-settings` 1.4.5 or later.
- Allow larger and smaller forecast batches. Configure hypothesis priors, evidence weights and decision thresholds, prediction confidence by mode and context, and unscoped outcome trace weights. Remove the unused per-tick prediction limit.
- Evaluate prospective follow-up forecasts against independent human observations and the pre-recorded last-choice baseline. Report paired wins and losses, precision, coverage, and withheld-candidate grades separately.
- Look up a prediction or hypothesis with `prediction(prediction_id:)` or `hypothesis(hypothesis_id:)`. Both original runner names remain available.
- Scope prediction reads, outcomes, and erasure by agent and person. Restrict accuracy and recent feedback to the requested domain.

### Fixed
- Enforce the Bayesian belief limit across concurrent admissions on a runner host. Return the bounded posterior stored after each batch normalization.
- Keep Bayesian log odds and information gain finite at extreme valid probabilities. Reject invalid bounds before updating evidence and remove the unused evidence limit.
- Preserve partial configuration and sibling settings across reloads. Keep the inference settings namespace independent of the runner host.
- Reject conflicting expiration receipts and invalid hypothesis priors. Report rejected memory writes without logging their payloads or losing accepted grades.
- Keep the prediction registry, confidence calculation and memory hook private to the runner.
- Initialize each prediction runner host's registry once, including hosts that skip the client constructor.
- Serialize hypothesis eviction, updates and reporting per engine. Return detached runner values and collection snapshots, and calculate confirmation rates from one status count.
- Flag incomplete or invalid forecast ownership with `:invalid_scope` so callers can distinguish it from a valid history without evidence.
- Keep the original prediction lifetime across settings changes and preserve the domain and confidence of retained grades when a smaller registry evicts their predictions.
- Synchronize hypothesis registry access from the first call on each runner host, including hosts created without a client constructor.
- Keep default prediction registries local to their owning host. Share only by injecting the same `prediction_stores:` map. Never publish scoped outcomes as public memory traces.
- Resolve a prediction once. Ignore conflicting receipts, stale results, and contradictory comparisons with a declared expectation. Expiration supplies no calibration evidence.
- Require `legion-logging` 1.5.0 or later. Report outcome storage failures without passing the provider exception or its payload to logging.
- Surface attempts to modify frozen memory when recording unscoped prediction outcomes.
- Reject duplicate hypothesis evidence IDs and invalid support values without changing the posterior.

## [0.2.0] - 2026-10-29
### Changed
- Default prediction clients and runner instances now share process-local state within the same identity partition. Pass `prediction_stores: {}` to a client when independent state ownership is required.
### Fixed
- Make prediction resolution single-use so duplicate or conflicting feedback cannot skew accuracy, overwrite accepted outcomes, or emit repeated outcome traces.
- Keep wrong-identity lookup, resolution, and erasure isolated. This release does not add restart persistence or infer missing caller identity.

## [0.1.11] - 2026-07-23
### Fixed
- Move `prediction_store` accessor into `Runners::Prediction` module so it works when extended onto RunnerHost (fixes NoMethodError during GAIA heartbeat tick)
- Remove `private` keyword from runner methods — runner modules must be fully accessible when extended

## [0.1.10] - 2026-07-16
### Added
- Per-identity prediction store and rolling accuracy: `PredictionStore` is now keyed by `identity:`, isolating each partner's predictions and outcomes
- `PredictionStore#erase_partner!(identity:)` — removes all predictions and outcomes for the given identity, raising `ArgumentError` on mismatch
- `Runners::Prediction#erase_partner!(identity:)` — delegates to the per-identity store, enabling selective data erasure
- All runner methods (`predict`, `resolve_prediction`, `pending_predictions`, `prediction_accuracy`, `expire_stale_predictions`, `get_prediction`) accept `identity:` kwarg to route to the correct store

## [0.1.9] - 2026-05-07
### Fixed
- Abductive reasoning decay now handles restored hypotheses with no `last_evaluated_at` timestamp instead of crashing the update cycle.

## [0.1.8] - 2026-04-22
### Added
- 7 new maintenance actors: FreeEnergy::Update (30s), BeliefRevision::Update (120s), RealityTesting::DecayBeliefs (300s), CognitiveCoherence::Update (120s), ExpectationViolation::DecayViolations (300s), AbductiveReasoning::Update (60s), CognitiveMomentum::Update (60s)
- `ExpectationViolation#decay_violations` method with configurable stale threshold

## [0.1.7] - 2026-04-15
### Changed
- Set `mcp_tools?`, `mcp_tools_deferred?`, and `transport_required?` to `false` — internal cognitive pipeline extension

## [Unreleased]

### Fixed
- add rolling_accuracy, error_rate, and resolved keys to predict return hash
- wire schema outcome-learning loop by providing resolved predictions array

## [0.1.5] - 2026-03-30

### Changed
- update to rubocop-legion 0.1.7, resolve all offenses

## [0.1.4] - 2026-03-26

### Changed
- fix remote_invocable? to use class method for local dispatch

## [0.1.3] - 2026-03-26

### Changed
- Migrate prediction runner from `Legion::Extensions::Memory::Runners::Traces` to `Legion::Extensions::Agentic::Memory::Trace::Runners::Traces`

## [0.1.2] - 2026-03-22

### Changed
- Add 7 runtime dependencies to gemspec: legion-cache, legion-crypt, legion-data, legion-json, legion-logging, legion-settings, legion-transport
- Replace direct Legion::Logging.* calls in all runner files with log.* via Legion::Logging::Helper
- Add Legion::Logging::Helper include to RealityEngine, MagnetEngine, and PerceptualField helper classes
- Add Legion::Extensions::Helpers::Lex include to AnalogicalReasoning runner module
- Update spec_helper to use real sub-gem helpers (TIER 1 pattern)

## [0.1.1] - 2026-03-18

### Changed
- Enforce IDEA_TYPES validation in Momentum::MomentumEngine#create_idea (returns nil for invalid types)

## [0.1.0] - 2026-03-18

### Added
- Initial release as domain consolidation gem
- Consolidated source extensions into unified domain gem under `Legion::Extensions::Agentic::<Domain>`
- All sub-modules loaded from single entry point
- Full spec suite with zero failures
- RuboCop compliance across all files
