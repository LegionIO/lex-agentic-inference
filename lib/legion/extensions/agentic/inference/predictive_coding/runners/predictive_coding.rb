# frozen_string_literal: true

require 'legion/logging'
require 'concurrent/atomic/atomic_reference'

require 'securerandom'
require 'legion/extensions/agentic/inference/predictive_coding/helpers/constants'
require 'legion/extensions/agentic/inference/predictive_coding/helpers/prediction_error'
require 'legion/extensions/agentic/inference/predictive_coding/helpers/generative_model'

module Legion
  module Extensions
    module Agentic
      module Inference
        module PredictiveCoding
          module Runners
            module PredictiveCoding
              @active_inferences = Concurrent::AtomicReference.new({}.freeze)
              @generative_model = Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::GenerativeModel.new

              def self.extended(host)
                unless host.instance_variable_defined?(:@active_inferences)
                  host.instance_variable_set(:@active_inferences, Concurrent::AtomicReference.new({}.freeze))
                end
                return if host.instance_variable_defined?(:@generative_model)

                host.instance_variable_set(:@generative_model,
                                           Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::GenerativeModel.new)
              end
              private_class_method :extended

              include Legion::Logging::Helper
              include Legion::Extensions::Helpers::Lex if Legion::Extensions.const_defined?(:Helpers, false) &&
                                                          Legion::Extensions::Helpers.const_defined?(:Lex, false)

              def generate_prediction(domain:, context: {}, **)
                prediction = generative_model.predict(domain: domain, context: context)
                log.debug "[predictive_coding] generate_prediction domain=#{domain} " \
                          "predicted=#{prediction[:predicted]} confidence=#{prediction[:confidence].round(3)}"
                { success: true, domain: domain, predicted: prediction[:predicted], confidence: prediction[:confidence] }
              end

              def report_outcome(domain:, predicted:, actual:, **)
                error = generative_model.update(domain: domain, predicted: predicted, actual: actual)
                log.debug "[predictive_coding] report_outcome domain=#{domain} " \
                          "error_magnitude=#{error.error_magnitude.round(3)} surprising=#{error.surprising?}"
                {
                  success:         true,
                  domain:          domain,
                  error_magnitude: error.error_magnitude,
                  weighted_error:  error.weighted_error,
                  precision:       error.precision,
                  surprising:      error.surprising?,
                  level:           error.level
                }
              end

              def precision_for(domain:, **)
                value = generative_model.precision_for(domain: domain)
                log.debug "[predictive_coding] precision_for domain=#{domain} precision=#{value.round(3)}"
                { success: true, domain: domain, precision: value }
              end

              def surprising_errors(**)
                errors = generative_model.surprising_errors
                log.debug "[predictive_coding] surprising_errors count=#{errors.size}"
                { success: true, errors: errors.map(&:to_h), count: errors.size }
              end

              def free_energy_status(**)
                fe    = generative_model.free_energy
                level = generative_model.free_energy_level
                log.debug "[predictive_coding] free_energy_status fe=#{fe.round(3)} level=#{level}"
                {
                  success:     true,
                  free_energy: fe,
                  level:       level,
                  model_stats: generative_model.to_h
                }
              end

              def active_inference_candidates(**)
                candidates = generative_model.active_inference_candidates
                log.debug "[predictive_coding] active_inference_candidates count=#{candidates.size}"
                { success: true, candidates: candidates, count: candidates.size }
              end

              def register_active_inference(domain:, action:, expected_outcome:, **)
                inference_id = SecureRandom.uuid
                record = {
                  inference_id:     inference_id,
                  domain:           domain.is_a?(String) ? domain.dup.freeze : domain,
                  action:           action.is_a?(String) ? action.dup.freeze : action,
                  expected_outcome: expected_outcome,
                  status:           :pending,
                  registered_at:    Time.now.utc
                }.freeze
                retained = @active_inferences.update do |entries|
                  prune_active_inferences(entries.merge(inference_id => record)).freeze
                end
                unless retained.key?(inference_id)
                  log.warn '[predictive_coding] register_active_inference capacity reached'
                  return { success: false, reason: :capacity }
                end

                log.info "[predictive_coding] register_active_inference domain=#{domain} id=#{inference_id}"
                { success: true, inference_id: inference_id, domain: domain, status: :pending }
              end

              def resolve_active_inference(domain:, action:, actual_outcome:, inference_id: nil, **)
                record = nil
                @active_inferences.update do |entries|
                  candidate = find_inference(domain, action, inference_id, entries)
                  record = candidate&.merge(status: :resolving)&.freeze
                  record ? entries.merge(record[:inference_id] => record).freeze : entries
                end
                unless record
                  log.warn "[predictive_coding] resolve_active_inference not found domain=#{domain}"
                  return { success: false, reason: :not_found }
                end

                expected = record[:expected_outcome]
                begin
                  error = generative_model.update(domain: record[:domain], predicted: expected, actual: actual_outcome)
                rescue StandardError => e
                  pending = record.merge(status: :pending).freeze
                  @active_inferences.update { |entries| entries.merge(record[:inference_id] => pending).freeze }
                  raise e
                end

                resolved = record.merge(status: :resolved, actual_outcome: actual_outcome,
                                        resolved_at: Time.now.utc, error_magnitude: error.error_magnitude).freeze
                @active_inferences.update { |entries| entries.merge(record[:inference_id] => resolved).freeze }

                log.info "[predictive_coding] resolve_active_inference domain=#{domain} " \
                         "error=#{error.error_magnitude.round(3)} id=#{record[:inference_id]}"

                {
                  success:         true,
                  inference_id:    record[:inference_id],
                  domain:          domain,
                  error_magnitude: error.error_magnitude,
                  action_helpful:  error.error_magnitude < Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::SURPRISE_THRESHOLD
                }
              end

              def update_predictive_coding(**)
                generative_model.decay_all
                pruned = prune_resolved_inferences
                log.debug "[predictive_coding] update_predictive_coding pruned_inferences=#{pruned}"
                { success: true, pruned_inferences: pruned }
              end

              def predictive_coding_stats(**)
                entries = active_inferences
                log.debug { "action=predictive_coding_stats active_inferences=#{entries.size}" }
                {
                  success:            true,
                  model:              generative_model.to_h,
                  active_inferences:  entries.size,
                  pending_inferences: entries.count { |_, value| value[:status] != :resolved }
                }
              end

              private

              def generative_model
                @generative_model ||= Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::GenerativeModel.new
              end

              def active_inferences
                @active_inferences.get
              end

              def prune_active_inferences(entries)
                max = Legion::Extensions::Agentic::Inference::PredictiveCoding::Helpers::Constants::MAX_ACTIVE_INFERENCES
                return entries unless entries.size > max

                sorted = entries.reject { |_, value| value[:status] == :resolving }.sort_by { |_, value| value[:registered_at] }
                ids = sorted.first(entries.size - max).map(&:first)
                entries.except(*ids)
              end

              def prune_resolved_inferences
                count = 0
                @active_inferences.update do |entries|
                  retained = entries.reject { |_, value| value[:status] == :resolved }
                  count = entries.size - retained.size
                  retained.freeze
                end
                count
              end

              def find_inference(domain, action, inference_id, entries)
                record = if inference_id.nil?
                           entries.values.find do |value|
                             value[:domain] == domain && value[:action] == action && value[:status] == :pending
                           end
                         else
                           entries[inference_id]
                         end
                record if record && record[:domain] == domain && record[:action] == action && record[:status] == :pending
              end
            end
          end
        end
      end
    end
  end
end
