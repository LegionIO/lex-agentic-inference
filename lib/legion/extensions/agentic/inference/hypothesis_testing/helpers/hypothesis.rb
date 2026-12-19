# frozen_string_literal: true

require 'securerandom'

module Legion
  module Extensions
    module Agentic
      module Inference
        module HypothesisTesting
          module Helpers
            class Hypothesis
              include Legion::Extensions::Agentic::Inference::HypothesisTesting::Helpers::Constants

              MAX_RECEIPTS = 512

              attr_reader :id, :description, :domain, :prior, :posterior,
                          :evidence_count, :status, :created_at

              def initialize(description:, domain: 'general',
                             prior: Legion::Extensions::Agentic::Inference::HypothesisTesting::Helpers::Constants::PRIOR_DEFAULT, **)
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

              def update_posterior!(evidence_strength:, supporting: true, evidence_id: nil, **)
                return :invalid_evidence unless [true, false].include?(supporting)
                unless evidence_strength.is_a?(Numeric) && evidence_strength.real? && evidence_strength.finite? && evidence_strength.positive?
                  return :invalid_evidence
                end
                return :duplicate_evidence if @receipts.key?(evidence_id)
                return :concluded if @status == :confirmed || @status == :disconfirmed

                unless evidence_id.nil?
                  return :invalid_evidence unless evidence_id.is_a?(String) && evidence_id.bytesize <= 128 && !evidence_id.strip.empty?
                  return :capacity_reached if @receipts.size >= MAX_RECEIPTS

                  @receipts[evidence_id] = true
                end

                @status = :testing
                weight  = Legion::Extensions::Agentic::Inference::HypothesisTesting::Helpers::Constants::EVIDENCE_WEIGHT * evidence_strength.clamp(0.0, 1.0)

                @posterior = if supporting
                               @posterior + (weight * (1.0 - @posterior))
                             else
                               @posterior - (weight * @posterior)
                             end

                @posterior = @posterior.clamp(0.0, 1.0).round(10)
                @evidence_count += 1
                self
              end

              def confirm!(**)
                @status    = :confirmed
                @posterior = [@posterior, Legion::Extensions::Agentic::Inference::HypothesisTesting::Helpers::Constants::CONFIRMATION_THRESHOLD].max.round(10)
                self
              end

              def disconfirm!(**)
                @status    = :disconfirmed
                @posterior = [@posterior, Legion::Extensions::Agentic::Inference::HypothesisTesting::Helpers::Constants::DISCONFIRMATION_THRESHOLD].min.round(10)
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
            end
          end
        end
      end
    end
  end
end
