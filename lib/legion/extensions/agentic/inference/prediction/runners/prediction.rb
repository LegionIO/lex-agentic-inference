# frozen_string_literal: true

require 'securerandom'
require 'legion/logging'
require 'legion/extensions/agentic/inference/settings'
require 'legion/extensions/agentic/inference/prediction/helpers/modes'
require 'legion/extensions/agentic/inference/prediction/helpers/prediction_store'

module Legion
  module Extensions
    module Agentic
      module Inference
        module Prediction
          module Runners
            module Prediction
              # Standalone clients and GAIA hosts share these operations.
              extend self
              include Legion::Logging::Helper

              # A runner host can skip Client#initialize. Publish a single host-local
              # registry before PredictionStore takes its own per-key lookup lock.
              STORE_REGISTRY_LOCK = Mutex.new.freeze
              private_constant :STORE_REGISTRY_LOCK

              def predict(mode:, context: {}, confidence: nil, description: nil, identity: nil, agent_id: nil, domain: nil, **)
                unless Legion::Extensions::Agentic::Inference::Prediction::Helpers::Modes.valid_mode?(mode: mode)
                  log.warn('action=predict reason=invalid_mode')
                  return { error: :invalid_mode, valid_modes: Legion::Extensions::Agentic::Inference::Prediction::Helpers::Modes::REASONING_MODES }
                end
                unless context.is_a?(Hash) && (!context.key?(:prediction_claim) || context[:prediction_claim].is_a?(Hash))
                  log.warn('action=predict reason=invalid_context')
                  return { error: :invalid_context }
                end

                unless Legion::Extensions::Agentic::Inference::Prediction::Helpers::Modes.valid_confidence?(value: confidence)
                  log.warn('action=predict reason=invalid_confidence')
                  return { error: :invalid_confidence }
                end

                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :prediction)
                limits = config[:prediction]
                store = prediction_store(identity: identity, agent_id: agent_id)
                domain ||= context[:domain] || context[:outcome_domain] || context.dig(:prediction_claim, :domain)
                log.debug { "action=predict mode=#{mode} scoped=#{!identity.nil? || !agent_id.nil?} estimated=#{confidence.nil?}" }
                prediction = {
                  prediction_id: SecureRandom.uuid,
                  mode:          mode,
                  domain:        domain,
                  context:       context,
                  confidence:    confidence || estimate_confidence(mode: mode, context: context, limits: limits),
                  description:   description,
                  status:        :pending,
                  created_at:    Time.now.utc,
                  horizon:       limits[:horizon_seconds]
                }

                store.write_prediction(prediction: prediction)

                actionable = prediction[:confidence] >= limits[:confidence_min]
                measurement = store.statistics(domain: domain, window: limits[:accuracy_window])
                rolling_accuracy = measurement[:accuracy] if measurement[:total_outcomes].positive?
                log.info "[prediction] new: mode=#{mode} confidence=#{prediction[:confidence].round(2)} " \
                         "actionable=#{actionable} accuracy=#{rolling_accuracy&.round(2)} id=#{prediction[:prediction_id]}"

                {
                  prediction_id:    prediction[:prediction_id],
                  mode:             mode,
                  confidence:       prediction[:confidence],
                  actionable:       actionable,
                  rolling_accuracy: rolling_accuracy,
                  error_rate:       rolling_accuracy && (1.0 - rolling_accuracy).round(4),
                  resolved:         store.recently_resolved(domain: domain, limit: limits[:recent_limit])
                }
              end

              def resolve_prediction(prediction_id:, outcome:, actual: nil, identity: nil, agent_id: nil, **)
                store = prediction_store(identity: identity, agent_id: agent_id)
                log.debug { "action=resolve_prediction check=grade scoped=#{!identity.nil? || !agent_id.nil?}" }
                result = store.grade(prediction_id: prediction_id, outcome: outcome, actual: actual)
                if result[:reason]
                  log.warn { "action=resolve_prediction prediction_id=#{prediction_id} reason=#{result[:reason]}" }
                  return { resolved: false, reason: result[:reason] }
                end

                log.info "[prediction] resolved #{prediction_id} outcome=#{outcome}"
                record_outcome_trace(prediction: result[:prediction], outcome: outcome) if identity.nil? && agent_id.nil?
                { resolved: true, prediction_id: prediction_id, outcome: outcome }
              end

              def pending_predictions(identity: nil, agent_id: nil, **)
                store = prediction_store(identity: identity, agent_id: agent_id)
                preds = store.pending
                log.debug "[prediction] pending count=#{preds.size}"
                { predictions: preds, count: preds.size }
              end

              def prediction_accuracy(window: nil, identity: nil, agent_id: nil, domain: nil, **)
                measurement = prediction_store(identity: identity, agent_id: agent_id).statistics(window: window, domain: domain)
                log.debug { "action=prediction_accuracy graded=#{measurement[:total_outcomes]} accuracy=#{measurement[:accuracy]}" }
                measurement
              end

              def expire_stale_predictions(identity: nil, agent_id: nil, **)
                result = prediction_store(identity: identity, agent_id: agent_id).expire_pending
                log.debug { "action=expire_stale_predictions pending=#{result[:remaining_pending]}" }
                log.info { "action=expire_stale_predictions expired=#{result[:expired_count]}" } if result[:expired_count].positive?
                result
              end

              def prediction(prediction_id:, identity: nil, agent_id: nil, **)
                store = prediction_store(identity: identity, agent_id: agent_id)
                pred = store.prediction(prediction_id: prediction_id)
                log.debug { "action=prediction found=#{!pred.nil?}" }
                pred ? { found: true, prediction: pred } : { found: false }
              end

              alias get_prediction prediction

              def erase_partner!(identity:, agent_id: nil, **)
                store = prediction_store(identity: identity, agent_id: agent_id)
                counts = store.erase_partner!(identity: identity, agent_id: agent_id)
                log.info { "action=erase_predictions predictions=#{counts[:predictions_erased]} outcomes=#{counts[:outcomes_erased]}" }
                counts
              end

              private

              def prediction_store(identity:, agent_id:)
                stores = STORE_REGISTRY_LOCK.synchronize { @prediction_stores ||= {} }
                Legion::Extensions::Agentic::Inference::Prediction::Helpers::PredictionStore.for_identity(
                  agent_id: agent_id, identity: identity, prediction_stores: stores
                )
              end

              def estimate_confidence(mode:, context:, limits:)
                base = limits[:mode_confidence][mode]
                richness_bonus = [context.size * limits[:context_weight], limits[:max_context_bonus]].min
                log.debug { "action=estimate_confidence base=#{base} bonus=#{richness_bonus}" }
                [base + richness_bonus, 1.0].min
              end

              def record_outcome_trace(prediction:, outcome:)
                # lex-agentic-memory is an optional provider for unscoped outcome traces.
                return unless defined?(Legion::Extensions::Agentic::Memory::Trace::Runners::Traces)
                return unless Legion::Extensions::Agentic::Inference::Prediction::Helpers::PredictionStore::GRADES.include?(outcome)

                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :prediction)
                limits = config[:prediction]
                type = outcome == :correct ? :semantic : :episodic
                runner = Object.new.extend(Legion::Extensions::Agentic::Memory::Trace::Runners::Traces)
                result = runner.store_trace(
                  type:                type,
                  content_payload:     "prediction #{outcome}: mode=#{prediction[:mode]} confidence=#{prediction[:confidence]}",
                  domain_tags:         ['prediction', prediction[:mode].to_s],
                  origin:              :direct_experience,
                  emotional_valence:   limits[:outcome_valence][outcome],
                  emotional_intensity: limits[:outcome_intensity][outcome],
                  unresolved:          outcome != :correct,
                  confidence:          prediction[:confidence]
                )
                unless result.is_a?(Hash) && result[:trace_id] && result[:success] != false && result[:stored] != false
                  log.warn '[prediction] memory did not store the outcome trace'
                  return
                end

                log.debug "[prediction] created #{type} trace for #{outcome} prediction"
              rescue IOError, SystemCallError, RuntimeError => e
                raise if e.is_a?(FrozenError)

                # The provider exception can retain raw data, causes and caller-supplied frames.
                error = IOError.new("Unable to persist prediction outcome (#{e.class.name})")
                frame = caller_locations(0, 1).first
                error.set_backtrace(["#{File.basename(frame.path)}:#{frame.lineno}:in '#{frame.base_label}'"])
                handle_exception(error, level: :warn, operation: :prediction_outcome_trace)
              end
            end
          end
        end
      end
    end
  end
end
