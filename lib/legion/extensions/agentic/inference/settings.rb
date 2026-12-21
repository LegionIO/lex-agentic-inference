# frozen_string_literal: true

require 'legion/settings'

module Legion
  module Extensions
    module Agentic
      module Inference
        # A nested client or a GAIA runner host has a different class namespace.
        # Resolve the extension's native settings on its owning module.
        extend Legion::Settings::Helper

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

        # Validate only the section used by this operation. Never fill a missing
        # value here or mutate the loader's hash or a request overlay.
        def self.validate_settings!(config:, section:, **)
          raise ArgumentError, 'agentic.inference must be a hash' unless config.is_a?(Hash)

          values = config[section]
          raise ArgumentError, "agentic.inference.#{section} must be a hash" unless values.is_a?(Hash)

          case section
          when :forecast_evaluation
            counts!(section: section, values: values, fields: %i[max_episodes horizon_seconds])
          when :prediction
            counts!(section: section, values: values, fields: %i[max_predictions max_outcomes accuracy_window recent_limit horizon_seconds])
            scores!(section: section, values: values, fields: %i[confidence_min context_weight max_context_bonus])
            scores!(section: 'prediction.mode_confidence', values: values[:mode_confidence],
                    fields: %i[fault_localization functional_mapping boundary_testing counterfactual], exact: true)
            scores!(section: 'prediction.outcome_valence', values: values[:outcome_valence], fields: %i[correct incorrect partial], minimum: -1, exact: true)
            scores!(section: 'prediction.outcome_intensity', values: values[:outcome_intensity], fields: %i[correct incorrect partial], exact: true)
          when :hypothesis_testing
            counts!(section: section, values: values, fields: %i[max_hypotheses max_receipts most_confident_limit report_limit])
            scores!(section: section, values: values, fields: %i[prior_default evidence_weight confirmation_threshold disconfirmation_threshold])
            if values[:disconfirmation_threshold] >= values[:confirmation_threshold]
              raise ArgumentError, 'hypothesis_testing.disconfirmation_threshold must be below confirmation_threshold'
            end
          else
            raise ArgumentError, 'unknown inference section'
          end
          nil
        end

        def self.counts!(section:, values:, fields:)
          fields.each do |key|
            value = values[key]
            raise ArgumentError, "#{section}.#{key} must be a positive integer" unless value.is_a?(Integer) && value.positive?
          end
        end

        def self.scores!(section:, values:, fields:, minimum: 0, exact: false)
          raise ArgumentError, "#{section} must contain only recognized weights" if exact && (!values.is_a?(Hash) || !(values.keys - fields).empty?)

          fields.each do |key|
            value = values[key]
            next if value.is_a?(Numeric) && value.real? && value.finite? && value.between?(minimum, 1)

            raise ArgumentError, "invalid #{section}.#{key}"
          end
        end

        private_class_method :counts!, :scores!
      end
    end
  end
end

# Forecast evaluation and the standalone clients can load before host discovery.
Legion::Settings.get.load_module_settings(extensions: { agentic: { inference: Legion::Extensions::Agentic::Inference.default_settings } })
