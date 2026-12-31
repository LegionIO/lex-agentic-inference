# frozen_string_literal: true

require 'legion/logging'

require 'securerandom'
require 'legion/extensions/agentic/inference/settings'

module Legion
  module Extensions
    module Agentic
      module Inference
        module Prediction
          module Helpers
            class PredictionStore
              include Legion::Logging::Helper

              GRADES = %i[correct incorrect partial].freeze

              attr_reader :identity, :agent_id

              @registry_lock = Mutex.new

              # The caller owns the registry. A host without an injected registry
              # cannot read private state created by any other host in this process.
              def self.for_identity(identity:, agent_id: nil, prediction_stores: {}, **)
                scope = [agent_id, identity].map do |value|
                  next if value.nil?
                  raise ArgumentError, 'blank prediction owner' if value.to_s.strip.empty?

                  value.to_s.dup.freeze
                end.freeze
                key = agent_id.nil? ? scope.last : scope
                # Two clients can share the same registry, but never the same client lock.
                @registry_lock.synchronize do
                  prediction_stores[key] ||= new(identity: scope.last, agent_id: scope.first)
                end
              end

              def initialize(identity: nil, agent_id: nil, **)
                @identity = identity.to_s.dup.freeze unless identity.nil?
                @agent_id = agent_id.to_s.dup.freeze unless agent_id.nil?
                @predictions = {}
                @outcomes = []
                @mutex = Mutex.new
              end

              def write_prediction(prediction:, **)
                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :prediction)
                capacity = config[:prediction][:max_predictions]
                log.debug { "action=write_prediction capacity=#{capacity}" }
                @mutex.synchronize do
                  id = prediction[:prediction_id] ||= SecureRandom.uuid
                  return id if @predictions.key?(id) || @outcomes.any? { |entry| entry[:prediction_id] == id }

                  prediction[:created_at] ||= Time.now.utc
                  prediction[:status] ||= :pending
                  (@predictions.size - capacity + 1).times { @predictions.shift }
                  @predictions[id] = copy(prediction)
                  id
                end
              end

              def prediction(prediction_id:, **)
                @mutex.synchronize do
                  pred = @predictions[prediction_id]
                  now = Time.now.utc
                  expire(pred, now) if pred && pred[:status] == :pending && stale?(pred, now)
                  copy(pred)
                end
              end

              def predictions(**)
                @mutex.synchronize { copy(@predictions) }
              end

              def outcomes(**)
                @mutex.synchronize { copy(@outcomes) }
              end

              def resolve(prediction_id:, outcome:, actual: nil, **)
                grade(prediction_id: prediction_id, outcome: outcome, actual: actual)[:prediction]
              end

              def grade(prediction_id:, outcome:, actual: nil, **)
                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :prediction)
                capacity = config[:prediction][:max_outcomes]
                log.debug { "action=grade expiry_requested=#{outcome == :expired} outcome_limit=#{capacity}" }
                @mutex.synchronize do
                  pred = @predictions[prediction_id]
                  return { reason: :not_found } unless pred
                  return { reason: :expired } if pred[:status] == :expired
                  return { reason: :already_resolved } unless pred[:status] == :pending
                  return { reason: :scope_mismatch } unless scoped?(pred, actual)

                  now = Time.now.utc
                  if stale?(pred, now) || outcome == :expired
                    expire(pred, now)
                    return outcome == :expired ? { prediction: copy(pred) } : { reason: :expired }
                  end
                  return { reason: :invalid_outcome } unless GRADES.include?(outcome)
                  return { reason: :contradictory_outcome } unless consistent?(pred, outcome, actual)

                  pred.merge!(status: outcome, actual: copy(actual), resolved_at: now)
                  # A retained grade can outlive its prediction after a capacity change.
                  @outcomes << { prediction_id: pred[:prediction_id], mode: pred[:mode], confidence: pred[:confidence],
                                 domain: domain_of(pred), outcome: outcome, at: now }
                  @outcomes.shift(@outcomes.size - capacity) if @outcomes.size > capacity
                  { prediction: copy(pred) }
                end
              end

              def expire_pending(**)
                @mutex.synchronize do
                  now = Time.now.utc
                  stale = @predictions.values.select { |pred| pred[:status] == :pending && stale?(pred, now) }
                  stale.each { |pred| expire(pred, now) }
                  { expired_count: stale.size, remaining_pending: @predictions.values.count { |pred| pred[:status] == :pending } }
                end
              end

              def pending(**)
                @mutex.synchronize do
                  now = Time.now.utc
                  @predictions.values.filter_map do |pred|
                    copy(pred) if pred[:status] == :pending && !stale?(pred, now)
                  end
                end
              end

              def accuracy(window: nil, domain: nil, **)
                statistics(window: window, domain: domain)[:accuracy]
              end

              def statistics(window: nil, domain: nil, **)
                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :prediction)
                limits = config[:prediction]
                window = limits[:accuracy_window] if window.nil?
                log.debug { "action=statistics window=#{window} domain_filter=#{!domain.nil?}" }
                @mutex.synchronize do
                  observations = matching(domain, limits[:max_outcomes])
                  recent = observations.last(window.clamp(0, observations.size))
                  ratio = recent.empty? ? 0.0 : recent.count { |row| row[:outcome] == :correct }.fdiv(recent.size)
                  { accuracy: ratio, total_outcomes: recent.size }
                end
              end

              def count(**)
                @mutex.synchronize { @predictions.size }
              end

              def resolved_count(**)
                @mutex.synchronize { @predictions.values.count { |pred| GRADES.include?(pred[:status]) } }
              end

              def recently_resolved(limit: nil, domain: nil, **)
                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :prediction)
                limits = config[:prediction]
                limit = limits[:recent_limit] if limit.nil?
                @mutex.synchronize do
                  observations = matching(domain, limits[:max_outcomes])
                  observations.last(limit.clamp(0, observations.size)).map do |entry|
                    copy({ prediction_id: entry[:prediction_id], domain: entry[:mode],
                         outcome_domain: entry[:domain], outcome: entry[:outcome],
                         accurate: entry[:outcome] == :correct, confidence: entry[:confidence],
                         resolved_at: entry[:at] })
                  end
                end
              end

              def erase_partner!(identity:, agent_id: nil, **)
                raise ArgumentError, 'prediction scope mismatch' unless @identity == identity&.to_s && @agent_id == agent_id&.to_s

                @mutex.synchronize do
                  counts = { erased: true, identity: identity, predictions_erased: @predictions.size, outcomes_erased: @outcomes.size }
                  @predictions.clear
                  @outcomes.clear
                  counts
                end
              end

              private

              def matching(domain, capacity)
                retained = @outcomes.size > capacity ? @outcomes.last(capacity) : @outcomes
                return retained if domain.nil?

                retained.select { |entry| entry[:domain].to_s == domain.to_s }
              end

              def domain_of(pred)
                pred[:domain] || pred.dig(:context, :domain) || pred.dig(:context, :outcome_domain) || pred[:mode]
              end

              def stale?(pred, now)
                pred[:horizon] && now - pred[:created_at] > pred[:horizon]
              end

              def expire(pred, now)
                pred[:status] = :expired
                pred[:resolved_at] = now
                pred.delete(:description)
                pred.delete(:context)
              end

              def consistent?(pred, outcome, actual)
                claim = pred.dig(:context, :prediction_claim)
                return true unless claim

                observed = actual.is_a?(Hash) ? actual[:observed_outcome] : actual
                return false unless claim.is_a?(Hash) && scalar?(claim[:expected_outcome]) && scalar?(observed)

                observed = observed.strip if observed.is_a?(String)
                match = claim[:expected_outcome] == observed
                outcome == (match ? :correct : :incorrect)
              end

              def scoped?(pred, actual)
                return true unless actual.is_a?(Hash)

                owner = { agent_id: @agent_id, identity: @identity, prediction_id: pred[:prediction_id],
                         conversation_id: pred.dig(:context, :conversation_id), exchange_id: pred.dig(:context, :exchange_id) }
                owner.all? { |name, expected| actual.fetch(name, expected) == expected && actual.fetch(name.to_s, expected) == expected }
              end

              def scalar?(value)
                case value
                when String then !value.strip.empty?
                when Integer, TrueClass, FalseClass then true
                when Float then value.finite?
                else false
                end
              end

              def copy(value)
                case value
                when String, Time then value.dup
                when Hash then value.transform_values { |item| copy(item) }
                when Array then value.map { |item| copy(item) }
                else value
                end
              end
            end
          end
        end
      end
    end
  end
end
