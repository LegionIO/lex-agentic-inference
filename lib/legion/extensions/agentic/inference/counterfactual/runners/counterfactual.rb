# frozen_string_literal: true

require 'legion/logging'

module Legion
  module Extensions
    module Agentic
      module Inference
        module Counterfactual
          module Runners
            module Counterfactual
              include Legion::Logging::Helper
              include Helpers::Constants
              include Legion::Extensions::Helpers::Lex if Legion::Extensions.const_defined?(:Helpers, false) &&
                                                          Legion::Extensions::Helpers.const_defined?(:Lex, false)

              def imagine_counterfactual(actual_outcome:, counterfactual_outcome:, antecedent:,
                                         scenario_type:, mutation_type:, domain:, plausibility:, **)
                unless COUNTERFACTUAL_TYPES.include?(scenario_type)
                  log.warn('action=imagine_counterfactual reason=invalid_scenario_type')
                  return { success: false, error: :invalid_scenario_type,
                           valid_types: COUNTERFACTUAL_TYPES }
                end

                unless MUTATION_TYPES.include?(mutation_type)
                  log.warn('action=imagine_counterfactual reason=invalid_mutation_type')
                  return { success: false, error: :invalid_mutation_type,
                           valid_types: MUTATION_TYPES }
                end

                scenario = engine.generate(
                  actual_outcome:         actual_outcome,
                  counterfactual_outcome: counterfactual_outcome,
                  antecedent:             antecedent,
                  scenario_type:          scenario_type,
                  mutation_type:          mutation_type,
                  domain:                 domain,
                  plausibility:           plausibility
                )

                log.info "[counterfactual] imagined: type=#{scenario_type} " \
                         "domain=#{domain} id=#{scenario.id}"

                { success: true, scenario: scenario.to_h }
              end

              def generate_alternatives(actual_outcome:, domain:, **)
                alternatives = engine.generate_alternatives(actual_outcome: actual_outcome, domain: domain)
                log.debug "[counterfactual] generated #{alternatives.size} alternatives for domain=#{domain}"
                { success: true, alternatives: alternatives.map(&:to_h), count: alternatives.size }
              end

              def resolve_counterfactual(scenario_id:, lesson:, **)
                scenario = engine.resolve(scenario_id: scenario_id, lesson: lesson)
                if scenario
                  log.info "[counterfactual] resolved: id=#{scenario_id}"
                  { success: true, scenario: scenario.to_h }
                else
                  log.warn "[counterfactual] resolve failed: id=#{scenario_id} not found"
                  { success: false, reason: :not_found }
                end
              end

              def compute_regret(scenario_id:, **)
                regret = engine.compute_regret(scenario_id: scenario_id)
                log.debug "[counterfactual] regret: id=#{scenario_id} value=#{regret.round(4)}"
                { success: true, scenario_id: scenario_id, regret: regret }
              end

              def net_regret_level(**)
                net = engine.net_regret
                log.debug "[counterfactual] net_regret=#{net.round(4)}"
                { success: true, net_regret: net }
              end

              def domain_regret(domain:, **)
                regret = engine.domain_regret(domain: domain)
                log.debug "[counterfactual] domain_regret: domain=#{domain} value=#{regret.round(4)}"
                { success: true, domain: domain, regret: regret }
              end

              def lessons_learned(**)
                lessons = engine.lessons_learned
                log.debug "[counterfactual] lessons_learned: count=#{lessons.size}"
                { success: true, lessons: lessons.map(&:to_h), count: lessons.size }
              end

              def update_counterfactual(**)
                engine.regret_decay
                log.debug '[counterfactual] regret decay applied'
                { success: true, action: :regret_decay }
              end

              def counterfactual_stats(**)
                stats = engine.to_h
                log.debug "[counterfactual] stats: total=#{stats[:total]} unresolved=#{stats[:unresolved]}"
                { success: true, stats: stats }
              end

              private

              def engine
                @engine ||= Helpers::CounterfactualEngine.new
              end
            end
          end
        end
      end
    end
  end
end
