# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Inference
        module HypothesisTesting
          module Helpers
            module Constants
              STATUS_LABELS = {
                proposed:     'Proposed',
                testing:      'Testing',
                confirmed:    'Confirmed',
                disconfirmed: 'Disconfirmed',
                inconclusive: 'Inconclusive'
              }.freeze

              CONFIDENCE_LABELS = %w[certain confident leaning uncertain agnostic].freeze
            end
          end
        end
      end
    end
  end
end
