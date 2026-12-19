# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Inference
        def self.default_settings(**)
          {
            forecast_evaluation: { max_episodes: 256, horizon_seconds: 3600 },
            prediction:          {
              max_predictions: 1024, max_outcomes: 500, accuracy_window: 100, recent_limit: 20,
              horizon_seconds: 3600, confidence_min: 0.65, context_weight: 0.02, max_context_bonus: 0.2,
              mode_confidence: { fault_localization: 0.7, functional_mapping: 0.6, boundary_testing: 0.5, counterfactual: 0.4 },
              outcome_valence: { correct: 0.3, incorrect: -0.5, partial: -0.2 },
              outcome_intensity: { correct: 0.3, incorrect: 0.6, partial: 0.4 }
            },
            hypothesis_testing:  {
              max_hypotheses: 300, max_receipts: 512, most_confident_limit: 5, report_limit: 3,
              prior_default: 0.5, evidence_weight: 0.1, confirmation_threshold: 0.8, disconfirmation_threshold: 0.2
            }
          }
        end
      end
    end
  end
end
