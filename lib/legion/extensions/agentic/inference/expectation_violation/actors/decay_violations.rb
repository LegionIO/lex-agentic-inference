# frozen_string_literal: true

require 'legion/extensions/actors/every'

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

              def time
                seconds = 300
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
