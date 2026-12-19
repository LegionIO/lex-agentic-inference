# frozen_string_literal: true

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
              attr_reader :id, :description, :domain, :prior, :posterior,
                          :evidence_count, :status, :created_at

              def initialize(description:, domain: 'general', prior: nil, **)
                prior = Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.hypothesis_testing[:prior_default] if prior.nil?
                @id             = SecureRandom.uuid
                @description    = description
                @domain         = domain
                @prior          = prior.clamp(0.0, 1.0)
                @posterior      = @prior
                @evidence_count = 0
                @receipts = {}
                @status         = :proposed
                @created_at     = Time.now.utc
              end

              def update_posterior!(evidence_strength:, supporting: true, evidence_id: nil, evaluate: false, **)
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

              def evaluate!(**)
                return self if concluded?

                apply_thresholds(policy: Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.hypothesis_testing)
                self
              end

              def confirm!(**)
                threshold = Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.hypothesis_testing[:confirmation_threshold]
                @status    = :confirmed
                @posterior = [@posterior, threshold].max.round(10)
                self
              end

              def disconfirm!(**)
                threshold = Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.hypothesis_testing[:disconfirmation_threshold]
                @status    = :disconfirmed
                @posterior = [@posterior, threshold].min.round(10)
                self
              end

              def confidence_label(**)
                Legion::Extensions::Agentic::Inference::HypothesisTesting::Helpers::Constants::CONFIDENCE_LABELS.each do |range, label|
                  return label if range.cover?(@posterior)
                end
                'agnostic'
              end

              def to_h
                {
                  id:               @id,
                  description:      @description,
                  domain:           @domain,
                  prior:            @prior,
                  posterior:        @posterior,
                  evidence_count:   @evidence_count,
                  status:           @status,
                  confidence_label: confidence_label,
                  created_at:       @created_at
                }
              end

              private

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
