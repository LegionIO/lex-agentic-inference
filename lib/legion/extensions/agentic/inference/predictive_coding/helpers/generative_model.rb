# frozen_string_literal: true

require 'legion/logging'
require 'concurrent/atomic/atomic_reference'

module Legion
  module Extensions
    module Agentic
      module Inference
        module PredictiveCoding
          module Helpers
            class GenerativeModel
              include Legion::Logging::Helper

              attr_reader :model_id, :created_at

              def initialize(model_id: nil, **)
                @model_id        = model_id || SecureRandom.uuid
                @created_at      = Time.now.utc
                @predictions     = {} # domain -> { value, confidence, updated_at }
                @learning = Concurrent::AtomicReference.new({
                  errors: [].freeze, precisions: {}.freeze, free_energy: 0.0, domains: {}.freeze
                }.freeze)
              end

              def predict(domain:, context: {}, **)
                state = @learning.get
                prior = state[:domains][domain]
                if prior
                  confidence = state[:precisions].fetch(domain, Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::DEFAULT_PRECISION)
                  value      = prior[:mean]
                else
                  confidence = Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::DEFAULT_PRECISION
                  value      = context[:expected] || context[:baseline] || 0.5
                end

                @predictions[domain] = { value: value, confidence: confidence, updated_at: Time.now.utc }

                { domain: domain, predicted: value, confidence: confidence }
              end

              def update(domain:, predicted:, actual:, **)
                actual_value = actual.to_f
                # Log the attempt before publication so a logging failure cannot partially train.
                log.debug { 'action=update_precision operation=prepare_outcome' }
                error = nil
                @learning.update do |state|
                  precision = state[:precisions].fetch(domain, Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::DEFAULT_PRECISION)
                  error = Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::PredictionError.new(
                    domain: domain, predicted: predicted, actual: actual, precision: precision
                  )
                  updated_learning(state, domain, actual_value, error)
                end
                error
              end

              def precision_for(domain:, **)
                @learning.get[:precisions].fetch(domain, Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::DEFAULT_PRECISION)
              end

              def free_energy(**)
                state = @learning.update do |previous|
                  recent = previous[:errors].last(50)
                  average = recent.empty? ? 0.0 : recent.sum(&:weighted_error) / recent.size
                  raw = average + (previous[:domains].size * Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::COMPLEXITY_PENALTY)
                  previous.merge(free_energy: ema(previous[:free_energy], raw,
                                                  Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::FREE_ENERGY_ALPHA)).freeze
                end
                state[:free_energy]
              end

              def free_energy_level(**)
                fe = free_energy
                Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::FREE_ENERGY_LEVELS.find do |_k, range|
                  range.cover?(fe)
                end&.first || :unknown
              end

              def active_inference_candidates(**)
                state = @learning.get
                state[:domains].keys.select do |domain|
                  precision = state[:precisions].fetch(domain, Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::DEFAULT_PRECISION)
                  recent_errors = state[:errors].select { |error| error.domain == domain }.last(10)
                  next false if recent_errors.empty?

                  avg_error = recent_errors.sum(&:error_magnitude) / recent_errors.size
                  avg_error > Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::SURPRISE_THRESHOLD && precision < 0.6
                end
              end

              def surprising_errors(**)
                @learning.get[:errors].select(&:surprising?)
              end

              def all_errors(**)
                @learning.get[:errors].dup
              end

              def decay_all(**)
                @learning.update do |state|
                  precisions = state[:precisions].transform_values do |current|
                    [current - Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::PRECISION_DECAY,
                     Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::PRECISION_FLOOR].max
                  end
                  state.merge(precisions: precisions.freeze).freeze
                end
                nil
              end

              def domain_count(**)
                @learning.get[:domains].size
              end

              def error_count(**)
                @learning.get[:errors].size
              end

              def to_h(**)
                state = @learning.get
                {
                  model_id:          @model_id,
                  created_at:        @created_at,
                  domain_count:      state[:domains].size,
                  error_count:       state[:errors].size,
                  free_energy:       free_energy.round(4),
                  free_energy_level: free_energy_level,
                  surprising_count:  state[:errors].count(&:surprising?),
                  domains:           domain_stats(state)
                }
              end

              private

              def updated_learning(state, domain, actual, error)
                precision = state[:precisions].fetch(domain, Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::DEFAULT_PRECISION)
                updated = ema(precision, 1.0 - error.error_magnitude, Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::PRECISION_ALPHA)
                precisions = state[:precisions].merge(domain => [updated, Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::PRECISION_FLOOR].max)
                previous = state[:domains][domain]
                model = if previous
                          { mean:  ema(previous[:mean], actual,
                                       Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::MODEL_LEARNING_RATE),
                            count: previous[:count] + 1 }
                        else
                          { mean: actual, count: 1 }
                        end
                domains = state[:domains].merge(domain => model.freeze)
                if domains.size > Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::MAX_MODELS
                  oldest_domain = domains.keys.first
                  domains.delete(oldest_domain)
                  precisions.delete(oldest_domain)
                end
                raw = error.error_magnitude + (domains.size * Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::COMPLEXITY_PENALTY)
                { errors: (state[:errors] + [error]).last(Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::MAX_ERROR_HISTORY).freeze,
                  precisions: precisions.freeze, domains: domains.freeze,
                  free_energy: ema(state[:free_energy], raw,
                                   Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::FREE_ENERGY_ALPHA) }.freeze
              end

              def ema(current, new_value, alpha)
                (alpha * new_value) + ((1.0 - alpha) * current)
              end

              def domain_stats(state)
                state[:domains].map do |domain, model|
                  {
                    domain:    domain,
                    mean:      model[:mean].round(4),
                    count:     model[:count],
                    precision: state[:precisions].fetch(domain, Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::DEFAULT_PRECISION).round(4)
                  }
                end
              end
            end
          end
        end
      end
    end
  end
end
