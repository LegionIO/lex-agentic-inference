# frozen_string_literal: true

require 'legion/logging'

module Legion
  module Extensions
    module Agentic
      module Inference
        module Affordance
          module Runners
            module Affordance
              include Legion::Logging::Helper
              include Legion::Extensions::Helpers::Lex if Legion::Extensions.const_defined?(:Helpers, false) &&
                                                          Legion::Extensions::Helpers.const_defined?(:Lex, false)

              def register_capability(name:, domain: :general, level: 1.0, **)
                log.debug "[affordance] capability: #{name} domain=#{domain}"
                cap = field.register_capability(name: name, domain: domain, level: level)
                if cap
                  log.info { "action=register_capability total=#{field.capabilities.size}" }
                  { success: true, capability: name, capabilities: field.capabilities.size }
                else
                  log.warn('action=register_capability reason=limit_reached')
                  { success: false, reason: :limit_reached }
                end
              end

              def set_environment(property:, value:, domain: :general, **)
                log.debug { "action=set_environment replacing=#{field.environment.key?(property)}" }
                result = field.set_environment(property: property, value: value, domain: domain)
                if result
                  log.info { "action=set_environment properties=#{field.environment.size}" }
                  { success: true, property: property }
                else
                  log.warn('action=set_environment reason=limit_reached')
                  { success: false, reason: :limit_reached }
                end
              end

              def detect_affordance(action:, domain:, affordance_type:, requires: [], relevance: nil, **)
                rel = relevance || Helpers::Constants::DEFAULT_RELEVANCE
                log.debug "[affordance] detect: #{action} type=#{affordance_type}"
                aff = field.detect_affordance(
                  action: action, domain: domain, affordance_type: affordance_type.to_sym,
                  requires: requires, relevance: rel
                )
                if aff
                  log.info { "action=detect_affordance affordance_id=#{aff.id}" }
                  { success: true, affordance: aff.to_h }
                else
                  log.warn('action=detect_affordance reason=invalid_or_full')
                  { success: false, reason: :invalid_or_full }
                end
              end

              def evaluate_action(action:, domain:, **)
                result = field.evaluate_action(action: action, domain: domain)
                log.debug "[affordance] evaluate: #{action} feasible=#{result[:feasible]}"
                { success: true, **result }
              end

              def actionable_affordances(**)
                items = field.actionable_affordances
                log.debug { "action=actionable_affordances count=#{items.size}" }
                { success: true, affordances: items, count: items.size }
              end

              def current_threats(**)
                items = field.threats
                log.debug { "action=current_threats count=#{items.size}" }
                { success: true, threats: items, count: items.size }
              end

              def affordances_in_domain(domain:, **)
                items = field.affordances_in(domain: domain)
                log.debug { "action=affordances_in_domain count=#{items.size}" }
                { success: true, affordances: items, count: items.size }
              end

              def update_affordances(**)
                log.debug '[affordance] tick'
                field.decay_all
                { success: true, remaining: field.affordances.size }
              end

              def affordance_stats(**)
                log.debug '[affordance] stats'
                { success: true, stats: field.to_h }
              end

              private

              def field
                @field ||= Helpers::AffordanceField.new
              end
            end
          end
        end
      end
    end
  end
end
