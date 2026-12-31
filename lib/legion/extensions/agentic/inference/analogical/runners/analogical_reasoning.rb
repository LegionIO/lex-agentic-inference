# frozen_string_literal: true

require 'legion/logging'

module Legion
  module Extensions
    module Agentic
      module Inference
        module Analogical
          module Runners
            module AnalogicalReasoning
              include Legion::Logging::Helper
              include Legion::Extensions::Helpers::Lex if Legion::Extensions.const_defined?(:Helpers, false) &&
                                                          Legion::Extensions::Helpers.const_defined?(:Lex, false)

              def create_analogy(source_domain:, target_domain:, mappings:, mapping_type: :relational, strength: nil, **)
                unless Helpers::Constants::MAPPING_TYPES.include?(mapping_type)
                  log.warn('action=create_analogy reason=invalid_mapping_type')
                  return { success: false, error: :invalid_mapping_type,
                           valid_types: Helpers::Constants::MAPPING_TYPES }
                end

                analogy = engine.create_analogy(
                  source_domain: source_domain,
                  target_domain: target_domain,
                  mappings:      mappings,
                  mapping_type:  mapping_type,
                  strength:      strength
                )

                log.info "[analogical_reasoning] created analogy id=#{analogy.id} " \
                         "#{source_domain}->#{target_domain} type=#{mapping_type}"

                { success: true, analogy_id: analogy.id, source_domain: source_domain,
                  target_domain: target_domain, mapping_type: mapping_type,
                  strength: analogy.strength, state: analogy.state }
              end

              def find_analogies(domain:, **)
                analogies = engine.find_analogies(domain: domain)
                log.debug "[analogical_reasoning] find domain=#{domain} count=#{analogies.size}"
                { success: true, domain: domain, analogies: analogies.map(&:to_h), count: analogies.size }
              end

              def apply_analogy(analogy_id:, source_element:, **)
                result = engine.apply_analogy(analogy_id: analogy_id, source_element: source_element)

                if result[:found]
                  log.info { "action=apply_analogy analogy_id=#{analogy_id} mapped=#{result[:mapped]}" }
                else
                  log.warn { "action=apply_analogy analogy_id=#{analogy_id} reason=not_found" }
                end

                { success: true }.merge(result)
              end

              def evaluate_similarity(source:, target:, **)
                score = engine.evaluate_similarity(source: source, target: target)
                above_threshold = score >= Helpers::Constants::SIMILARITY_THRESHOLD

                log.debug "[analogical_reasoning] similarity=#{score.round(3)} " \
                          "above_threshold=#{above_threshold}"

                { success: true, similarity_score: score, above_threshold: above_threshold,
                  threshold: Helpers::Constants::SIMILARITY_THRESHOLD }
              end

              def cross_domain_transfer(analogy_id:, source_knowledge:, **)
                result = engine.cross_domain_transfer(analogy_id: analogy_id, source_knowledge: source_knowledge)

                if result[:transferred]
                  log.info { "action=cross_domain_transfer analogy_id=#{analogy_id} coverage=#{result[:coverage]&.round(2)}" }
                else
                  log.warn { "action=cross_domain_transfer analogy_id=#{analogy_id} reason=not_found" }
                end

                { success: true }.merge(result)
              end

              def reinforce_analogy(analogy_id:, success:, **)
                result = engine.reinforce_analogy(analogy_id: analogy_id, success: success)

                if result[:reinforced]
                  log.info { "action=reinforce_analogy analogy_id=#{analogy_id} success=#{success} state=#{result[:state]}" }
                else
                  log.warn { "action=reinforce_analogy analogy_id=#{analogy_id} reason=not_found" }
                end

                { success: true }.merge(result)
              end

              def productive_analogies(**)
                analogies = engine.productive_analogies
                log.debug "[analogical_reasoning] productive count=#{analogies.size}"
                { success: true, analogies: analogies.map(&:to_h), count: analogies.size }
              end

              def update_analogical_reasoning(**)
                engine.decay_all
                pruned = engine.prune_stale
                log.debug "[analogical_reasoning] decay+prune pruned=#{pruned}"
                { success: true, pruned: pruned }
              end

              def analogical_reasoning_stats(**)
                stats = engine.to_h
                log.debug "[analogical_reasoning] stats total=#{stats[:total_analogies]}"
                { success: true }.merge(stats)
              end

              private

              def engine
                @engine ||= Helpers::AnalogyEngine.new
              end
            end
          end
        end
      end
    end
  end
end
