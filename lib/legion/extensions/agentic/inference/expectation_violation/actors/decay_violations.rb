# frozen_string_literal: true

require 'legion/extensions/actors/every'
require 'legion/extensions/agentic/inference/settings'

module Legion
  module Extensions
    module Agentic
      module Inference
        module ExpectationViolation
          module Actor
            class DecayViolations < Legion::Extensions::Actors::Every
              def runner_class
                Legion::Extensions::Agentic::Inference::ExpectationViolation::Runners::ExpectationViolation
              end

              def runner_function
                'decay_violations'
              end

              def time(**)
                config = Legion::Extensions::Agentic::Inference.settings
                policy = config[:expectation_violation] if config.is_a?(Hash)
                seconds = policy[:decay_interval_seconds] if policy.is_a?(Hash)
                unless seconds.is_a?(Integer) && seconds.positive?
                  raise ArgumentError, 'expectation_violation.decay_interval_seconds must be a positive integer'
                end

                log.debug { "action=schedule runner=#{runner_function} interval_seconds=#{seconds}" }
                seconds
              end

              def run_now?
                false
              end

              def use_runner?
                false
              end

              def check_subtask?
                false
              end

              def generate_task?
                false
              end
            end
          end
        end
      end
    end
  end
end
