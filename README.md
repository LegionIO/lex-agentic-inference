# lex-agentic-inference

Domain consolidation gem for reasoning, inference, and belief management. Bundles 27 source extensions into one loadable unit under `Legion::Extensions::Agentic::Inference`.

## Overview

**Gem**: `lex-agentic-inference`
**Version**: 0.2.6
**Namespace**: `Legion::Extensions::Agentic::Inference`

## Sub-Modules

| Sub-Module | Source Gem | Purpose |
|---|---|---|
| `Inference::Abductive` | `lex-abductive-reasoning` | Best-explanation inference — hypothesis generation and ranking |
| `Inference::Analogical` | `lex-analogical-reasoning` | Structural analogy mapping between domains |
| `Inference::ArgumentMapping` | `lex-argument-mapping` | Argument tree — premises, conclusions, objections, rebuttals |
| `Inference::Bayesian` | `lex-bayesian-belief` | Bayesian belief updating with likelihood ratios |
| `Inference::BeliefRevision` | `lex-belief-revision` | AGM-model contraction, expansion, and revision |
| `Inference::CausalAttribution` | `lex-causal-attribution` | Weiner's attribution model — internal/external, stable/unstable |
| `Inference::CausalReasoning` | `lex-causal-reasoning` | Causal graph inference, do-calculus |
| `Inference::Counterfactual` | `lex-counterfactual` | Nearest-world counterfactual simulation |
| `Inference::HypothesisTesting` | `lex-hypothesis-testing` | Scientific reasoning loop — generate, predict, test, evaluate |
| `Inference::Prediction` | `lex-prediction` | Forward-model prediction — four modes, rolling accuracy tracking |
| `Inference::PredictiveCoding` | `lex-predictive-coding` | Hierarchical predictive coding with precision-weighted error |
| `Inference::PredictiveProcessing` | `lex-predictive-processing` | Unified perception/action loop |
| `Inference::FreeEnergy` | `lex-free-energy` | Friston Free Energy Principle — minimize prediction error |
| `Inference::Intuition` | `lex-intuition` | Fast heuristic-based inference |
| `Inference::Schema` | `lex-schema` | Organized knowledge structures — schema activation |
| `Inference::ExpectationViolation` | `lex-expectation-violation` | Surprise from violated predictions |
| `Inference::UncertaintyTolerance` | `lex-uncertainty-tolerance` | Tolerance for ambiguity and incomplete information |
| `Inference::RealityTesting` | `lex-reality-testing` | Tests whether beliefs match available evidence |
| `Inference::Affordance` | `lex-affordance` | Gibson affordance theory — action possibilities from environment |
| `Inference::EnactiveCognition` | `lex-enactive-cognition` | Varela/Maturana enactivism — sensorimotor loops as meaning |
| `Inference::PerceptualInference` | `lex-perceptual-inference` | Bayesian perception — sensory likelihoods + priors |
| `Inference::Coherence` | `lex-cognitive-coherence` | Belief coherence assessment and maintenance |
| `Inference::Debugging` | `lex-cognitive-debugging` | Systematic diagnosis of cognitive errors |
| `Inference::Horizon` | `lex-cognitive-horizon` | Reasoning boundary and scope management |
| `Inference::Gravity` | `lex-cognitive-gravity` | Attractor patterns in belief space |
| `Inference::Momentum` | `lex-cognitive-momentum` | Inference momentum — continuation bias in reasoning chains |
| `Inference::Magnet` | `lex-cognitive-magnet` | Magnetic pull of salient attractors |

## Actors

Set positive whole seconds under `extensions.agentic.inference`. Each actor reads its interval at startup. Restart the timer to apply an interval change.

| Actor | Default | Component setting | What It Does |
|-------|---------|-------------------|--------------|
| `Abductive::Actor::UpdateAbductiveReasoning` | 60s | `abductive.update_interval_seconds` | Prunes low-probability hypotheses |
| `Affordance::Actor::Scan` | 30s | `affordance.scan_interval_seconds` | Calls `update_affordances` to decay existing affordances |
| `BeliefRevision::Actor::UpdateBeliefRevision` | 120s | `belief_revision.update_interval_seconds` | AGM contraction on low-confidence beliefs |
| `Coherence::Actor::UpdateCognitiveCoherence` | 120s | `coherence.update_interval_seconds` | Recomputes coherence scores across belief graph |
| `ExpectationViolation::Actor::DecayViolations` | 300s | `expectation_violation.decay_interval_seconds` | Decays stale expectation violation records |
| `FreeEnergy::Actor::UpdateFreeEnergy` | 30s | `free_energy.update_interval_seconds` | Minimizes free energy — updates variational estimates |
| `Horizon::Actor::Adjust` | 60s | `horizon.adjust_interval_seconds` | Calls `horizon_status` to report current projections |
| `Momentum::Actor::UpdateCognitiveMomentum` | 60s | `momentum.update_interval_seconds` | Decays inference momentum, updates continuation bias |
| `Prediction::Actor::ExpirePredictions` | 300s | `prediction.expiration_interval_seconds` | Calls `expire_stale_predictions` for the runner's unscoped predictions |
| `PredictiveCoding::Actor::Decay` | 60s | `predictive_coding.decay_interval_seconds` | Calls `update_predictive_coding` to prune resolved inferences |
| `RealityTesting::Actor::DecayBeliefs` | 300s | `reality_testing.decay_interval_seconds` | Decays beliefs that are no longer supported by evidence |

## Installation

```ruby
gem 'lex-agentic-inference'
```

## Evaluating the next human request

GAIA records the forecast and its comparison baseline **before** a human follows up. The evaluator consumes a bounded chronological history for one relationship and task, without loading actors or retaining state.

```ruby
require 'legion/extensions/agentic/inference/forecast_evaluation'

grades = Legion::Extensions::Agentic::Inference.evaluate_forecasts(
  task: 'release_review',
  episodes: [
    { id: 'question-42', conversation: 'thread-9', task: 'release_review', source: 'human',
      forecast_id: 'turn-41', at: 100, observed_at: 160, evidence_ids: ['question-30'],
      predicted: 'rollback', baseline: 'upgrade', follow_up: 'rollback' }
  ]
)
grades.values_at(:samples, :hits, :wins) # => [1, 1, 1]
```

Use one observation per conversation and unique event IDs. When working with mixed owners, supply both `identity:` and `agent_id:` on the call and rows. Do not pass message content. The caller owns durable storage, provenance, expiry at issuance and removal of withdrawn evidence.

Omit both owner fields for unscoped rows. A partial scope or a blank or non-string owner returns `status: :invalid_input` and `error: :invalid_scope` with zero samples. A valid scope without eligible forecasts returns `status: :insufficient_evidence`.

Precision uses only issued forecasts. Coverage uses all observed opportunities, including abstentions. Baseline comparisons and lift use only opportunities on which both methods forecast. Missing denominators yield `nil`. A withheld `candidate` receives a separate diagnostic grade without changing the official results. Legacy rows without anchor metadata can contribute historical precision but cannot invent baseline comparisons.

## Operational logging

Inference uses the existing `Legion::Logging` level. At `debug`, inspect actor intervals, capacity checks, ranking limits and evidence selection. At `info`, follow a prediction or hypothesis by its full ID from creation to resolution. A `warn` explains a rejected grade, missing target or invalid input.

For forecast evaluation, compare the supplied, eligible and independent counts in `action=select_forecasts` with the evaluated, hit and paired counts in `action=evaluate_forecasts`. Insufficient evidence stays at debug level. These summaries omit episode contents and owner fields.

## Resolving an active inference

Register and resolve an observed action on the same predictive-coding client or
runner host, preserving its original domain and action:

```ruby
require 'legion/extensions/agentic/inference/predictive_coding/client'

client = Legion::Extensions::Agentic::Inference::PredictiveCoding::Client.new
registration = client.register_active_inference(domain: 'inventory', action: 'refresh', expected_outcome: 1.0)
client.resolve_active_inference(domain: 'inventory', action: 'refresh', actual_outcome: 0.0,
                                inference_id: registration.fetch(:inference_id))
```

An explicit ID must match the pending record's original domain and action, using
Ruby equality without string/symbol coercion. Unknown, mismatched, already claimed
or resolved IDs return `{ success: false, reason: :not_found }` without training.
Omitting the ID selects the first pending record for the exact domain/action pair.
An atomic claim admits one updater per record; concurrent duplicate resolutions
do not wait for that updater. Model state changes once per successful resolution.
An in-flight claim cannot be pruned. At capacity, registration evicts the oldest
unclaimed record; if all existing slots are in flight, it returns
`{ success: false, reason: :capacity }`.

The native updater prepares its changes before atomically publishing learning.
A calculation failure leaves its model unchanged, restores the pending record,
and propagates. An exception after the updater returns does not release the
claim for retraining. Injected models must preserve this exception contract.

Registration and model state are volatile and tied to their runner host. Restart
loses both; it neither grades nor recovers a pending action. An ID miss does not
authorize registering a replacement to replay an old outcome. Separate processes
cannot resolve each other's IDs. Imagined alternatives supply no observed outcome.
Direct `report_outcome` observations remain independent. The claim does not
make the model a durable outcome ledger or authorize replay after an uncertain result.

## Inference settings

The settings below live under `extensions.agentic.inference`. Loading the evaluator or a Bayesian, prediction or hypothesis client registers the extension's defaults with `legion-settings` 1.4.5 or later. Each operation reads the current configuration, including partial overrides and request overlays. A malformed value raises `ArgumentError` when an operation uses that section.

| Section | Defaults | Effect |
|---|---|---|
| `bayesian` | `max_hypotheses: 200`, `max_history: 300` | Refuse new beliefs at capacity. Keep the newest evidence for each belief. |
| `bayesian` | `ranking_limit: 5`, `stale_seconds: 120` | Set the number of most or least probable beliefs and the age after which a belief is stale. Explicit query limits and age thresholds take precedence. |
| `bayesian` | `prior_default: 0.5`, `decay_rate: 0.01` | Set the initial prior and the fraction of the distance back to that prior covered by each decay step. Zero disables decay. |
| `bayesian` | `prior_floor: 0.001`, `prior_ceiling: 0.999` | Bound initial priors, posterior updates, projections, normalization and decay. |
| `bayesian` | `likelihood_floor: 0.001`, `likelihood_ceiling: 0.999` | Bound the likelihood used for both information gain and actual evidence. Surprise uses the floor and is zero for a certain observation. |
| `confidence_thresholds` | `certain: 0.9`, `confident: 0.7`, `leaning: 0.5`, `uncertain: 0.3` | Set the inclusive lower bound for each confidence label. Lower scores are `doubtful` for Bayesian beliefs and `agnostic` for hypotheses. These labels do not affect verdicts. |
| `forecast_evaluation` | `max_episodes: 256`, `horizon_seconds: 3600` | Reject an entire batch over budget. Include observations through the exact deadline. |
| `expectation_violation` | `decay_interval_seconds: 300`, `threshold_seconds: 3600` | The timer checks only its interval at startup. Each sweep checks the current age threshold and removes only older violations. An invalid threshold returns a failure without pruning. An explicit `threshold_seconds:` overrides it for one call. |
| `prediction` | `max_predictions: 1024`, `max_outcomes: 500` | Retain predictions and grades separately for each owner. |
| `prediction` | `accuracy_window: 100`, `recent_limit: 20` | Set the default number of outcomes for accuracy and recent feedback. Explicit query sizes stay within retained history. |
| `prediction` | `horizon_seconds: 3600`, `confidence_min: 0.65` | Set the lifetime and action threshold for newly issued predictions. |
| `prediction` | `expiration_interval_seconds: 300` | Set the sweep interval when the host starts the expiration timer. Restart the timer to apply an interval change. |
| `prediction` | `mode_confidence` defaults to `fault_localization: 0.7`, `functional_mapping: 0.6`, `boundary_testing: 0.5`, `counterfactual: 0.4` | Estimate confidence when the caller omits a score. |
| `prediction` | `context_weight: 0.02`, `max_context_bonus: 0.2` | Add the weight for each context field, up to the bonus limit. |
| `prediction` | `outcome_valence` defaults to `correct: 0.3`, `incorrect: -0.5`, `partial: -0.2` | Set the valence of an unscoped memory trace. |
| `prediction` | `outcome_intensity` defaults to `correct: 0.3`, `incorrect: 0.6`, `partial: 0.4` | Set the intensity of an unscoped memory trace. |
| `hypothesis_testing` | `max_hypotheses: 300`, `max_receipts: 512` | Bound hypotheses per owner and distinct evidence IDs per hypothesis. A full receipt set rejects additional evidence. |
| `hypothesis_testing` | `most_confident_limit: 5`, `report_limit: 3` | Select how many ranked hypotheses to return in a query and in a report. |
| `hypothesis_testing` | `default_domain: "general"`, `prior_default: 0.5`, `evidence_weight: 0.1` | Use a nonblank domain when omitted, initialize a hypothesis and scale each observation. |
| `hypothesis_testing` | `confirmation_threshold: 0.8`, `disconfirmation_threshold: 0.2` | Confirm at or above the upper threshold and disconfirm at or below the lower threshold. |

Counts and durations must be positive integers. Operators can raise or lower both the 256-episode default and the one-hour horizon. Each observation still permits at most four evidence IDs. Scores and weights must be finite numbers from zero through one, except for valence, which ranges from −1 through 1. The disconfirmation threshold must be below the confirmation threshold. A reload leaves concluded hypotheses and previously counted evidence intact.

Both Bayesian bound pairs must satisfy `0 < floor < ceiling < 1` so log odds and information gain stay finite. Confidence thresholds must decrease strictly in the order shown. Existing beliefs retain their original priors. Lowering Bayesian capacity leaves existing beliefs in place. Lowering `max_history` trims each belief's evidence on its next update. Batch updates return the stored posterior for each updated belief after normalization and clamping.

This example restricts evaluation to 32 episodes over fifteen minutes, retains 20 observations per belief and disables Bayesian decay.

```json
{
  "extensions": {
    "agentic": {
      "inference": {
        "forecast_evaluation": { "max_episodes": 32, "horizon_seconds": 900 },
        "bayesian": { "max_history": 20, "decay_rate": 0 }
      }
    }
  }
}
```

Callers can read the same limits before submitting a history, even before host discovery. The settings helper returns the live configuration. Treat it as read-only.

```ruby
require 'legion/extensions/agentic/inference/settings'
limits = Legion::Extensions::Agentic::Inference.settings[:forecast_evaluation]
limits.values_at(:max_episodes, :horizon_seconds) # => [32, 900] with the example settings
```

The evaluator never changes stored rows. Record the original deadline when issuing a forecast and exclude expired evidence before submitting eligible episodes. Keep the latest eligible episodes within `max_episodes`. The prediction runner retains each issued horizon across configuration changes. Reducing prediction storage capacity evicts the oldest entries on the next write. A retained grade still refers to its original prediction after eviction.

## Prediction ownership

Starting in 0.2.1, each client or runner host owns its in-memory prediction registry.
Default clients no longer share a process-wide partition as they did in 0.2.0.
To let cooperating clients see the same predictions, inject the same map when you create them.

```ruby
require 'legion/extensions/agentic/inference/prediction/client'

stores = {}
writer = Legion::Extensions::Agentic::Inference::Prediction::Client.new(prediction_stores: stores)
reader = Legion::Extensions::Agentic::Inference::Prediction::Client.new(prediction_stores: stores)
scope = { agent_id: 'reviewer', identity: 'reader' }
id = writer.predict(mode: :functional_mapping, domain: 'review', **scope).fetch(:prediction_id)
reader.resolve_prediction(prediction_id: id, outcome: :correct, **scope)
writer.prediction_accuracy(domain: 'review', **scope) # => { accuracy: 1.0, total_outcomes: 1 }
```

Supply the same verified `agent_id:` and `identity:` for lookup, resolution and erasure.
Omitting both selects the registry's unscoped partition. Registries last only for the process lifetime.

Concurrent first calls on a runner host share its prediction registry. Hypothesis proposals and evidence updates serialize with reports for that owner. Runner responses and helper collection reads are snapshots. The object returned by the engine's `propose` method remains a live handle for callers that update it directly.

Only the first resolution of a pending prediction counts. Repeated or conflicting feedback
returns `resolved: false, reason: :already_resolved`. Lookup accepts both `prediction` and
`get_prediction`. Resolving an unknown ID in the selected partition returns `reason: :not_found`.
Use `domain:` to restrict accuracy and recent feedback to one task. The registry keeps the last
500 observed outcomes by default. Expired predictions contribute no grades. A receipt with
an inconsistent owner, exchange or conversation cannot expire or grade a prediction.

When `lex-agentic-memory` is loaded, unscoped outcomes can produce a memory trace.
Scoped outcomes stay private. A failed trace write leaves the accepted grade intact.

## Development

```bash
bundle install
bundle exec rspec
bundle exec rubocop      # 0 offenses
```

## License

MIT
