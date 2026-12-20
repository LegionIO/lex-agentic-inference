# frozen_string_literal: true

require 'securerandom'
require 'legion/logging'
require 'legion/extensions/agentic/inference/helpers/forecast_settings'

module Legion
  module Extensions
    module Agentic
      module Inference
        module Prediction
          module Runners
            module Prediction
              # Clients also run without the optional LegionIO extension host.
              include Legion::Logging::Helper
              include Legion::Extensions::Helpers::Lex if Legion::Extensions.const_defined?(:Helpers, false) &&
                                                          Legion::Extensions::Helpers.const_defined?(:Lex, false)

              # A runner host can skip Client#initialize. Publish a single host-local
              # registry before PredictionStore takes its own per-key lookup lock.
              STORE_REGISTRY_LOCK = Mutex.new
              private_constant :STORE_REGISTRY_LOCK

              def predict(mode:, context: {}, confidence: nil, description: nil, identity: nil, agent_id: nil, domain: nil, **)
                unless Legion::Extensions::Agentic::Inference::Prediction::Helpers::Modes.valid_mode?(mode: mode)
                  return { error: :invalid_mode, valid_modes: Legion::Extensions::Agentic::Inference::Prediction::Helpers::Modes::REASONING_MODES }
                end
                return { error: :invalid_context } unless context.is_a?(Hash) && (!context.key?(:prediction_claim) || context[:prediction_claim].is_a?(Hash))
                unless Legion::Extensions::Agentic::Inference::Prediction::Helpers::Modes.valid_confidence?(value: confidence)
                  return { error: :invalid_confidence }
                end

                limits = Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.prediction
                store = prediction_store(identity: identity, agent_id: agent_id)
                domain ||= context[:domain] || context[:outcome_domain] || context.dig(:prediction_claim, :domain)
                prediction = {
                  prediction_id: SecureRandom.uuid,
                  mode:          mode,
                  domain:        domain,
                  context:       context,
                  confidence:    confidence || estimate_confidence(mode: mode, context: context),
                  description:   description,
                  status:        :pending,
                  created_at:    Time.now.utc,
                  horizon:       limits[:horizon_seconds]
                }

                store.write_prediction(prediction: prediction)

                actionable = prediction[:confidence] >= limits[:confidence_min]
                measurement = store.statistics(domain: domain, window: limits[:accuracy_window])
                rolling_accuracy = measurement[:accuracy] if measurement[:total_outcomes].positive?
                log.debug "[prediction] new: mode=#{mode} confidence=#{prediction[:confidence].round(2)} " \
                          "actionable=#{actionable} accuracy=#{rolling_accuracy&.round(2)} id=#{prediction[:prediction_id][0..7]}"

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
                result = store.grade(prediction_id: prediction_id, outcome: outcome, actual: actual)
                return { resolved: false, reason: result[:reason] } if result[:reason]

                log.info "[prediction] resolved #{prediction_id[0..7]} outcome=#{outcome}"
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
                prediction_store(identity: identity, agent_id: agent_id).statistics(window: window, domain: domain)
              end

              def expire_stale_predictions(identity: nil, agent_id: nil, **)
                prediction_store(identity: identity, agent_id: agent_id).expire_pending
              end

              def prediction(prediction_id:, identity: nil, agent_id: nil, **)
                store = prediction_store(identity: identity, agent_id: agent_id)
                pred = store.prediction(prediction_id: prediction_id)
                pred ? { found: true, prediction: pred } : { found: false }
              end

              alias get_prediction prediction

              def erase_partner!(identity:, agent_id: nil, **)
                store = prediction_store(identity: identity, agent_id: agent_id)
                store.erase_partner!(identity: identity, agent_id: agent_id)
              end

              def prediction_store(identity: nil, agent_id: nil, **)
                stores = STORE_REGISTRY_LOCK.synchronize { @prediction_stores ||= {} }
                Legion::Extensions::Agentic::Inference::Prediction::Helpers::PredictionStore.for_identity(
                  agent_id: agent_id, identity: identity, prediction_stores: stores
                )
              end

              def estimate_confidence(mode:, context:, **)
                limits = Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.prediction
                defaults = limits[:mode_confidence]
                base = defaults.fetch(mode, defaults[:boundary_testing])
                richness_bonus = [context.size * limits[:context_weight], limits[:max_context_bonus]].min
                [base + richness_bonus, 1.0].min
              end

              def record_outcome_trace(prediction:, outcome:, **)
                # lex-agentic-memory is an optional provider for unscoped outcome traces.
                return unless defined?(Legion::Extensions::Agentic::Memory::Trace::Runners::Traces)
                return unless Legion::Extensions::Agentic::Inference::Prediction::Helpers::PredictionStore::GRADES.include?(outcome)

                limits = Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.prediction
                type = outcome == :correct ? :semantic : :episodic
                runner = Object.new.extend(Legion::Extensions::Agentic::Memory::Trace::Runners::Traces)
                runner.store_trace(
                  type:                type,
                  content_payload:     "prediction #{outcome}: mode=#{prediction[:mode]} confidence=#{prediction[:confidence]}",
                  domain_tags:         ['prediction', prediction[:mode].to_s],
                  origin:              :direct_experience,
                  emotional_valence:   limits[:outcome_valence].fetch(outcome),
                  emotional_intensity: limits[:outcome_intensity].fetch(outcome),
                  unresolved:          outcome != :correct,
                  confidence:          prediction[:confidence]
                )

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
