# lex-agentic-inference

`Legion::Extensions::Agentic::Inference` groups prediction, hypothesis testing,
belief revision, causal reasoning and other [inference modules](README.md#sub-modules).

## Prediction ownership

- Each client or runner host owns an in-memory registry. Pass a shared
  `prediction_stores:` map only to cooperating clients. Keep `agent_id:` and
  `identity:` consistent across prediction, lookup, resolution and removal.
- Preserve the lock around the first registry access on a runner host.
  The store locks partition creation separately so two clients can share a map.
  Resolve a pending prediction once. Expiration never grades a prediction.
- `Legion::Extensions::Agentic::Inference::Prediction::Actor::ExpirePredictions`
  calls `expire_stale_predictions` for the unscoped partition. Its interval
  defaults to 300 seconds and is independent of a prediction's issued horizon.
- `predict` returns both `confidence` and `rolling_accuracy`. The latter is
  `nil` until an outcome is graded. Use `domain:` to keep
  feedback for unrelated tasks separate.

## Hypotheses and forecasts

The hypothesis runner locks first access to the engine for each owner. The
engine serializes evidence updates, eviction and reporting. Runner results
are snapshots. The engine's `propose` result remains a live hypothesis.

`Legion::Extensions::Agentic::Inference::ForecastEvaluation` evaluates independent
outcomes. Supply verified owner IDs together and keep the original deadline
when restoring a forecast. See [forecast evaluation](README.md#evaluating-the-next-human-request).

## Configuration

[Defaults](lib/legion/extensions/agentic/inference/settings.rb) register under
`extensions.agentic.inference`. Use the native settings helper. Keep prediction
retention, hypothesis thresholds, Bayesian limits and forecast windows in their
respective sections. See [the settings reference](README.md#inference-settings)
and [the timer list](README.md#actors).
