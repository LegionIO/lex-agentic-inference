# frozen_string_literal: true

require 'legion/extensions/agentic/inference/helpers/forecast_settings'

module Legion
  module Extensions
    module Agentic
      module Inference
        module HypothesisTesting
          module Helpers
            class HypothesisEngine
              attr_reader :hypotheses

              def initialize(**)
                @hypotheses = {}
                @evaluation_lock = Mutex.new
              end

              def propose(description:, domain: 'general', prior: nil, **)
                policy = Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.hypothesis_testing
                prior = policy[:prior_default] if prior.nil?
                h = Legion::Extensions::Agentic::Inference::HypothesisTesting::Helpers::Hypothesis.new(description: description, domain: domain, prior: prior)
                (@hypotheses.size - policy[:max_hypotheses] + 1).times { @hypotheses.shift }
                @hypotheses[h.id] = h
                h
              end

              def test_hypothesis(hypothesis_id:, evidence_strength:, supporting: true, evidence_id: nil, **)
                @evaluation_lock.synchronize do
                  h = @hypotheses[hypothesis_id]
                  return nil unless h

                  h.update_posterior!(evidence_strength: evidence_strength, supporting: supporting, evidence_id: evidence_id, evaluate: true)
                end
              end

              def evaluate(hypothesis_id:, **)
                @hypotheses[hypothesis_id]&.evaluate!
              end

              def competing_hypotheses(domain:, **)
                @hypotheses.values.select { |h| h.domain == domain }
              end

              def most_confident(limit: nil, **)
                limit = Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.hypothesis_testing[:most_confident_limit] if limit.nil?
                @hypotheses.values
                           .sort_by { |h| -h.posterior }
                           .first([limit, @hypotheses.size].min)
              end

              def confirmation_rate
                total = @hypotheses.values.count { |h| %i[confirmed disconfirmed].include?(h.status) }
                return 0.0 if total.zero?

                confirmed = @hypotheses.values.count { |h| h.status == :confirmed }
                (confirmed.to_f / total).round(10)
              end

              def hypothesis_report
                limit = Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.hypothesis_testing[:report_limit]
                by_status = @hypotheses.values.group_by(&:status).transform_values(&:count)
                {
                  total:             @hypotheses.size,
                  by_status:         by_status,
                  confirmation_rate: confirmation_rate,
                  most_confident:    most_confident(limit: limit).map(&:to_h)
                }
              end

              def to_h
                {
                  hypotheses:        @hypotheses.values.map(&:to_h),
                  confirmation_rate: confirmation_rate,
                  total:             @hypotheses.size
                }
              end
            end
          end
        end
      end
    end
  end
end
