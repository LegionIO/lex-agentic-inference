# frozen_string_literal: true

require 'monitor'
require 'securerandom'
require 'legion/extensions/agentic/inference/helpers/forecast_settings'
require 'legion/extensions/agentic/inference/hypothesis_testing/helpers/constants'

module Legion
  module Extensions
    module Agentic
      module Inference
        module HypothesisTesting
          module Helpers
            class Hypothesis
              attr_reader :id, :prior, :created_at

              def initialize(description:, domain: 'general', prior: nil, lock: ::Monitor.new, **)
                prior = Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.hypothesis_testing[:prior_default] if prior.nil?
                @lock           = lock
                @id             = SecureRandom.uuid.freeze
                @description    = copy(description)
                @domain         = copy(domain)
                @prior          = prior.clamp(0.0, 1.0)
                @posterior      = @prior
                @evidence_count = 0
                @receipts       = {}
                @status         = :proposed
                @created_at     = Time.now.utc.freeze
              end

              def description = copy(@description)
              def domain = copy(@domain)
              def posterior = @lock.synchronize { @posterior }
              def status = @lock.synchronize { @status }
              def evidence_count = @lock.synchronize { @evidence_count }

              def update_posterior!(evidence_strength:, supporting: true, evidence_id: nil, evaluate: false, **)
                @lock.synchronize do
                  apply_evidence(evidence_strength: evidence_strength, supporting: supporting, evidence_id: evidence_id, evaluate: evaluate)
                end
              end

              def apply_evidence(evidence_strength:, supporting:, evidence_id:, evaluate:)
                return :invalid_evidence unless [true, false].include?(supporting)
                unless evidence_strength.is_a?(Numeric) && evidence_strength.real? && evidence_strength.finite? && evidence_strength.positive?
                  return :invalid_evidence
                end
                return :duplicate_evidence if @receipts.key?(evidence_id)
                return :concluded if concluded?

                policy = Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.hypothesis_testing
                unless evidence_id.nil?
                  return :invalid_evidence unless evidence_id.is_a?(String) && evidence_id.bytesize <= 128 && !evidence_id.strip.empty?
                  return :capacity_reached if @receipts.size >= policy[:max_receipts]

                  @receipts[evidence_id] = true
                end

                @status = :testing
                weight = policy[:evidence_weight] * evidence_strength.clamp(0.0, 1.0)

                @posterior = if supporting
                               @posterior + (weight * (1.0 - @posterior))
                             else
                               @posterior - (weight * @posterior)
                             end

                @posterior = @posterior.clamp(0.0, 1.0).round(10)
                @evidence_count += 1
                apply_thresholds(policy: policy) if evaluate
                self
              end
              private :apply_evidence

              def evaluate!(**)
                @lock.synchronize do
                  return self if concluded?

                  apply_thresholds(policy: Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.hypothesis_testing)
                  self
                end
              end

              def confirm!(**)
                threshold = Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.hypothesis_testing[:confirmation_threshold]
                @lock.synchronize do
                  @status    = :confirmed
                  @posterior = [@posterior, threshold].max.round(10)
                  self
                end
              end

              def disconfirm!(**)
                threshold = Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.hypothesis_testing[:disconfirmation_threshold]
                @lock.synchronize do
                  @status    = :disconfirmed
                  @posterior = [@posterior, threshold].min.round(10)
                  self
                end
              end

              def confidence_label(**)
                value = posterior
                Legion::Extensions::Agentic::Inference::HypothesisTesting::Helpers::Constants::CONFIDENCE_LABELS.each do |range, label|
                  return label if range.cover?(value)
                end
                'agnostic'
              end

              def to_h
                @lock.synchronize do
                  {
                    id:               @id.dup,
                    description:      description,
                    domain:           domain,
                    prior:            @prior,
                    posterior:        @posterior,
                    evidence_count:   @evidence_count,
                    status:           @status,
                    confidence_label: confidence_label.dup,
                    created_at:       @created_at.dup
                  }
                end
              end

              private

              def copy(value)
                case value
                when Hash then value.transform_values { |item| copy(item) }
                when Array then value.map { |item| copy(item) }
                else value.dup
                end
              end

              def initialize_copy(original)
                super
                @lock = ::Monitor.new
                @receipts = @receipts.dup
              end

              def concluded?
                %i[confirmed disconfirmed].include?(@status)
              end

              # Use the same settings snapshot for the evidence and its verdict.
              def apply_thresholds(policy:)
                @status = :confirmed if @posterior >= policy[:confirmation_threshold]
                @status = :disconfirmed if @posterior <= policy[:disconfirmation_threshold]
                @posterior = @posterior.round(10) if concluded?
              end
            end
          end
        end
      end
    end
  end
end
