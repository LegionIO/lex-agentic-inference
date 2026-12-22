# frozen_string_literal: true

require 'legion/logging'

require 'monitor'
require 'legion/extensions/agentic/inference/settings'
require 'legion/extensions/agentic/inference/hypothesis_testing/helpers/hypothesis'

module Legion
  module Extensions
    module Agentic
      module Inference
        module HypothesisTesting
          module Helpers
            class HypothesisEngine
              include Legion::Logging::Helper

              def initialize(**)
                @hypotheses = {}
                # Helper callers retain the object returned by propose. Its
                # mutations must use the same lock as reports and eviction.
                @lock = ::Monitor.new
              end

              def hypotheses(**)
                @lock.synchronize { @hypotheses.transform_values(&:dup) }
              end

              def hypothesis(hypothesis_id:, **)
                @lock.synchronize { @hypotheses[hypothesis_id]&.to_h }
              end

              def size(**)
                @lock.synchronize { @hypotheses.size }
              end

              def propose(description:, domain: nil, prior: nil, snapshot: false, **)
                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :hypothesis_testing)
                limits = config[:hypothesis_testing]
                prior = limits[:prior_default] if prior.nil?
                domain = limits[:default_domain] if domain.nil?
                log.debug { "action=propose prior=#{prior} capacity=#{limits[:max_hypotheses]}" }
                h = Legion::Extensions::Agentic::Inference::HypothesisTesting::Helpers::Hypothesis.new(
                  description: description, domain: domain, prior: prior, lock: @lock
                )
                @lock.synchronize do
                  (@hypotheses.size - limits[:max_hypotheses] + 1).times { @hypotheses.shift }
                  @hypotheses[h.id] = h
                  snapshot ? h.to_h : h
                end
              end

              def test_hypothesis(hypothesis_id:, evidence_strength:, supporting: true, evidence_id: nil, snapshot: false, **)
                log.debug { "action=test_hypothesis has_evidence_id=#{!evidence_id.nil?} supporting=#{supporting == true}" }
                @lock.synchronize do
                  h = @hypotheses[hypothesis_id]
                  return nil unless h

                  result = h.update_posterior!(evidence_strength: evidence_strength, supporting: supporting, evidence_id: evidence_id, evaluate: true)
                  snapshot && result.equal?(h) ? h.to_h : result
                end
              end

              def evaluate(hypothesis_id:, snapshot: false, **)
                @lock.synchronize do
                  h = @hypotheses[hypothesis_id]&.evaluate!
                  snapshot ? h&.to_h : h
                end
              end

              def competing_hypotheses(domain:, **)
                @lock.synchronize { @hypotheses.values.select { |h| h.domain == domain }.map(&:dup) }
              end

              def most_confident(limit: nil, **)
                if limit.nil?
                  config = Legion::Extensions::Agentic::Inference.settings
                  Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :hypothesis_testing)
                  limit = config[:hypothesis_testing][:most_confident_limit]
                end
                @lock.synchronize { ranked(limit: limit).map(&:dup) }
              end

              def confirmation_rate(**)
                @lock.synchronize { rate(counts: @hypotheses.values.map(&:status).tally) }
              end

              def hypothesis_report(**)
                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :hypothesis_testing)
                limit = config[:hypothesis_testing][:report_limit]
                @lock.synchronize do
                  counts = @hypotheses.values.map(&:status).tally
                  {
                    total:             @hypotheses.size,
                    by_status:         counts,
                    confirmation_rate: rate(counts: counts),
                    most_confident:    ranked(limit: limit).map(&:to_h)
                  }
                end
              end

              def to_h(**)
                rows = @lock.synchronize { @hypotheses.values.map(&:to_h) }
                { hypotheses: rows, confirmation_rate: rate(counts: rows.map { |row| row[:status] }.tally), total: rows.size }
              end

              private

              def ranked(limit:)
                @hypotheses.values.sort_by { |h| -h.posterior }.first(limit.clamp(0, @hypotheses.size))
              end

              def rate(counts:)
                confirmed = counts.fetch(:confirmed, 0)
                total = confirmed + counts.fetch(:disconfirmed, 0)
                total.zero? ? 0.0 : confirmed.fdiv(total).round(10)
              end
            end
          end
        end
      end
    end
  end
end
