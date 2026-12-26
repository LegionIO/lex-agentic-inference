# frozen_string_literal: true

require 'legion/logging'

module Legion
  module Extensions
    module Agentic
      module Inference
        module Intuition
          module Runners
            module Intuition
              include Legion::Logging::Helper
              include Helpers::Constants
              include Legion::Extensions::Helpers::Lex if defined?(Legion::Extensions::Helpers::Lex)

              def learn_intuitive_pattern(cue:, response:, domain: :general, strength: DEFAULT_CONFIDENCE, **)
                pattern = engine.learn_pattern(cue: cue, response: response, domain: domain, strength: strength)
                unless pattern
                  log.warn('action=learn_intuitive_pattern reason=limit_reached')
                  return { success: false, reason: :limit_reached }
                end

                log.info { "action=learn_intuitive_pattern pattern_id=#{pattern.id} strength=#{pattern.strength}" }
                { success: true, pattern_id: pattern.id, strength: pattern.strength }
              end

              def intuitive_recognize(input_cue:, domain: nil, **)
                matches = engine.recognize(input_cue: input_cue, domain: domain)
                log.debug { "action=intuitive_recognize matches=#{matches.size}" }
                {
                  success: true,
                  matches: matches.map { |m| { pattern_id: m[:pattern].id, score: m[:score].round(4) } },
                  count:   matches.size
                }
              end

              def intuit_response(input_cue:, domain: nil, **)
                result = engine.intuit(input_cue: input_cue, domain: domain)
                unless result
                  log.debug('action=intuit_response reason=no_match')
                  return { success: false, reason: :no_match }
                end

                log.debug('action=intuit_response matched=true')
                { success: true }.merge(result)
              end

              def reinforce_intuition(pattern_id:, success:, **)
                result = engine.reinforce_pattern(pattern_id: pattern_id, success: success)
                unless result
                  log.warn('action=reinforce_intuition reason=not_found')
                  return { success: false, reason: :not_found }
                end

                log.info { "action=reinforce_intuition pattern_id=#{pattern_id} strength=#{result.round(4)}" }
                { success: true, pattern_id: pattern_id, strength: result.round(4) }
              end

              def add_intuitive_heuristic(name:, heuristic_type:, domain: :general, **)
                heuristic = engine.add_heuristic(name: name, heuristic_type: heuristic_type, domain: domain)
                unless heuristic
                  log.warn('action=add_intuitive_heuristic reason=limit_reached')
                  return { success: false, reason: :limit_reached }
                end

                log.info { "action=add_intuitive_heuristic heuristic_id=#{heuristic.id}" }
                { success: true, heuristic_id: heuristic.id }
              end

              def apply_intuitive_heuristic(heuristic_id:, **)
                result = engine.apply_heuristic(heuristic_id: heuristic_id)
                unless result
                  log.warn('action=apply_intuitive_heuristic reason=not_found')
                  return { success: false, reason: :not_found }
                end

                log.info { "action=apply_intuitive_heuristic heuristic_id=#{heuristic_id}" }
                { success: true }.merge(result)
              end

              def reliable_intuitions(**)
                patterns = engine.reliable_patterns
                log.debug { "action=reliable_intuitions count=#{patterns.size}" }
                { success: true, patterns: patterns, count: patterns.size }
              end

              def expert_intuitions(**)
                patterns = engine.expert_patterns
                log.debug { "action=expert_intuitions count=#{patterns.size}" }
                { success: true, patterns: patterns, count: patterns.size }
              end

              def update_intuition(**)
                engine.decay_all
                log.debug { "action=update_intuition patterns=#{engine.patterns.size}" }
                { success: true }.merge(engine.to_h)
              end

              def intuition_stats(**)
                log.debug { "action=intuition_stats patterns=#{engine.patterns.size} heuristics=#{engine.heuristics.size}" }
                { success: true }.merge(engine.to_h)
              end

              private

              def engine
                @engine ||= Helpers::IntuitionEngine.new
              end
            end
          end
        end
      end
    end
  end
end
