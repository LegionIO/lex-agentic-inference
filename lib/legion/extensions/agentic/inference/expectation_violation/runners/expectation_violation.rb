# frozen_string_literal: true

require 'legion/logging'
require 'legion/extensions/agentic/inference/settings'

module Legion
  module Extensions
    module Agentic
      module Inference
        module ExpectationViolation
          module Runners
            module ExpectationViolation
              include Legion::Logging::Helper
              include Legion::Extensions::Helpers::Lex if Legion::Extensions.const_defined?(:Helpers, false) &&
                                                          Legion::Extensions::Helpers.const_defined?(:Lex, false)

              UNSPECIFIED = Object.new.freeze
              private_constant :UNSPECIFIED

              def create_expectation(context:, domain:, expected_value: nil, tolerance: 0.2, **)
                exp = engine.create_expectation(
                  context:        context,
                  domain:         domain.to_sym,
                  expected_value: expected_value || Helpers::Constants::DEFAULT_EXPECTATION,
                  tolerance:      tolerance
                )
                log.info { "action=create_expectation expectation_id=#{exp.id} tolerance=#{tolerance}" }
                { success: true, expectation: exp.to_h }
              end

              def evaluate_expectation(expectation_id:, actual_value:, **)
                result = engine.evaluate_against(expectation_id: expectation_id, actual_value: actual_value)
                if result[:success]
                  log.info { "action=evaluate_expectation expectation_id=#{expectation_id} violated=#{result[:violated]} type=#{result[:type]}" }
                else
                  log.warn { "action=evaluate_expectation expectation_id=#{expectation_id} reason=not_found" }
                end
                result
              end

              def adapt_expectation_value(expectation_id:, actual_value:, **)
                result = engine.adapt_expectation(expectation_id: expectation_id, actual_value: actual_value)
                if result[:success]
                  log.info { "action=adapt_expectation_value expectation_id=#{expectation_id} adapted=true" }
                else
                  log.warn { "action=adapt_expectation_value expectation_id=#{expectation_id} reason=not_found" }
                end
                result
              end

              def recent_violations_report(limit: 10, **)
                violations = engine.recent_violations(limit: limit)
                log.debug "[expectation_violation] recent count=#{violations.size}"
                { success: true, violations: violations, count: violations.size }
              end

              def violations_by_type_report(type:, **)
                violations = engine.violations_by_type(type: type.to_sym)
                log.debug '[expectation_violation] by_type ' \
                          "type=#{type} count=#{violations.size}"
                { success: true, violations: violations, count: violations.size }
              end

              def most_violated_expectations(limit: 5, **)
                exps = engine.most_violated(limit: limit)
                log.debug "[expectation_violation] most_violated count=#{exps.size}"
                { success: true, expectations: exps.map(&:to_h), count: exps.size }
              end

              def decay_violations(threshold_seconds: UNSPECIFIED, **)
                if threshold_seconds.equal?(UNSPECIFIED)
                  config = Legion::Extensions::Agentic::Inference.settings
                  policy = config[:expectation_violation] if config.is_a?(Hash)
                  threshold_seconds = policy[:threshold_seconds] if policy.is_a?(Hash)
                  unless threshold_seconds.is_a?(Integer) && threshold_seconds.positive?
                    raise ArgumentError, 'expectation_violation.threshold_seconds must be a positive integer'
                  end
                end

                cutoff = Time.now.utc - threshold_seconds
                pruned = engine.prune_stale_violations(cutoff: cutoff)
                log.debug "[expectation_violation] decay_violations pruned=#{pruned} threshold=#{threshold_seconds}s"
                { success: true, pruned: pruned }
              rescue StandardError => e
                handle_exception(e, level: :warn, operation: :decay_violations)
                { success: false, error: e.message }
              end

              def expectation_violation_stats(**)
                stats = engine.to_h
                log.debug '[expectation_violation] stats ' \
                          "total=#{stats[:total_expectations]}"
                { success: true }.merge(stats)
              end

              private

              def engine
                @engine ||= Helpers::ViolationEngine.new
              end
            end
          end
        end
      end
    end
  end
end
