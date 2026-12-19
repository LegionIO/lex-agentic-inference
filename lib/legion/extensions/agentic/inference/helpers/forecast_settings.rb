# frozen_string_literal: true

require 'legion/settings'
require 'legion/settings/helper'
require 'legion/settings/deep_merge'
require 'legion/extensions/agentic/inference/settings'

module Legion
  module Extensions
    module Agentic
      module Inference
        module Helpers
          # Read a fresh snapshot for each operation, including calls before
          # extension discovery merges defaults into the host's settings.
          module ForecastSettings
            extend Legion::Settings::Helper

            def self.limits(**)
              policy(section: :forecast_evaluation)
            end

            def self.prediction(**)
              policy(section: :prediction)
            end

            def self.hypothesis_testing(**)
              values = policy(section: :hypothesis_testing)
              if values[:disconfirmation_threshold] >= values[:confirmation_threshold]
                raise ArgumentError, 'hypothesis_testing.disconfirmation_threshold must be below confirmation_threshold'
              end

              values
            end

            def self.policy(section:)
              configured = settings
              raise ArgumentError, 'agentic.inference must be a hash' unless configured.is_a?(Hash)

              defaults = Legion::Extensions::Agentic::Inference.default_settings.fetch(section)
              merged = Legion::Settings::DeepMerge.merge_defaults(defaults: { section => defaults }, settings: configured)
              values = merged.fetch(section)
              raise ArgumentError, "agentic.inference.#{section} must be a hash" unless values.is_a?(Hash)

              defaults.to_h do |key, default|
                value = values.fetch(key)
                path = "agentic.inference.#{section}.#{key}"
                if default.is_a?(Hash)
                  value = weights(path: path, value: value, fields: default.keys, minimum: key == :outcome_valence ? -1 : 0)
                elsif default.is_a?(Float)
                  raise ArgumentError, "invalid #{path}" unless score?(value: value, minimum: 0)
                elsif !value.is_a?(Integer) || !value.positive?
                  raise ArgumentError, "#{path} must be a positive integer"
                end
                [key, value]
              end.freeze
            end

            def self.weights(path:, value:, fields:, minimum:)
              raise ArgumentError, "#{path} must contain only recognized weights" unless value.is_a?(Hash) && (value.keys - fields).empty?

              fields.to_h do |name|
                weight = value.fetch(name)
                raise ArgumentError, "invalid #{path}.#{name}" unless score?(value: weight, minimum: minimum)

                [name, weight]
              end.freeze
            end

            def self.score?(value:, minimum:)
              value.is_a?(Numeric) && value.real? && value.finite? && value.between?(minimum, 1)
            end

            private_class_method :policy, :weights, :score?
          end
        end
      end
    end
  end
end
